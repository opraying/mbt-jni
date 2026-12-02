///|
/// Guava `ListenableFuture` and Kotlin `suspend` functions from MoonBit.
///
/// - `future_on_done`: a MoonBit callback once the future completes (on the
///   completing thread, through a direct executor).
/// - `future_get`: `Future.get(timeout, MILLISECONDS)`; a timeout or a failed
///   future raises `JniError::Exception`.
/// - `future_await`: suspend an `@async` task until the future completes.
/// - `call_suspend` / `await_suspend`: call a Kotlin `suspend` function through
///   its JVM signature (the trailing `Continuation` parameter) and wait for the
///   result, blocking (not on the main thread) or in `@async`.
///
/// The classes (`com.google.common.util.concurrent.ListenableFuture`,
/// `kotlin.coroutines.*`) come with androidx; these functions are only usable in
/// an APK that packs them.

///|
let m_add_listener : MemberCell = MemberCell::make(
  b"com/google/common/util/concurrent/ListenableFuture", b"addListener", b"(Ljava/lang/Runnable;Ljava/util/concurrent/Executor;)V",
  false,
)

///|
let m_future_get : MemberCell = MemberCell::make(
  b"java/util/concurrent/Future", b"get", b"(JLjava/util/concurrent/TimeUnit;)Ljava/lang/Object;",
  false,
)

///|
let m_future_done : MemberCell = MemberCell::make(
  b"java/util/concurrent/Future", b"isDone", b"()Z", false,
)

///|
let m_future_cancel : MemberCell = MemberCell::make(
  b"java/util/concurrent/Future", b"cancel", b"(Z)Z", false,
)

///|
let f_time_unit_milliseconds : FieldCell = FieldCell::make(
  b"java/util/concurrent/TimeUnit", b"MILLISECONDS", b"Ljava/util/concurrent/TimeUnit;",
  true,
)

///|
let cached_time_unit_ms : @ref.Ref[JObject?] = @ref.Ref(None)

///|
fn time_unit_milliseconds() -> JObject raise JniError {
  match cached_time_unit_ms.val {
    Some(unit) => unit
    None =>
      match f_time_unit_milliseconds.get_static_obj() {
        Some(unit) => {
          cached_time_unit_ms.val = Some(unit)
          unit
        }
        None => {
          check_jni()
          raise Missing
        }
      }
  }
}

///|
let m_run : MemberCell = MemberCell::make(
  b"java/lang/Runnable", b"run", b"()V", false,
)

///|
let direct : @ref.Ref[JObject?] = @ref.Ref(None)

///|
/// One `Executor` that runs each task on the calling thread.
fn direct_executor() -> JObject raise JniError {
  match direct.val {
    Some(exec) => exec
    None => {
      let exec = implement([b"java/util/concurrent/Executor"], (name, args) => {
        if name == "execute" {
          match args.get(0) {
            Some(Some(task)) => m_run.invoke_void(task, Args::make(0))
            _ => ()
          }
        }
        None
      })
      direct.val = Some(exec)
      exec
    }
  }
}

///|
/// `future.addListener(on_done, directExecutor)`: `on_done` runs on the thread
/// that completes `future` (now, on this thread, if it is already done).
pub fn future_on_done(
  future : JObject,
  on_done : () -> Unit,
) -> Unit raise JniError {
  let task = runnable(on_done)
  let exec = direct_executor()
  let args = m_add_listener.borrow_args(2)
  args.set_obj(0, task)
  args.set_obj(1, exec)
  m_add_listener.invoke_void(future, args)
  m_add_listener.release_args()
  keepalive(task)
  keepalive(exec)
  check_jni()
}

///|
/// `Future.isDone()`.
pub fn future_done(future : JObject) -> Bool {
  m_future_done.invoke_bool(future, Args::make(0))
}

///|
/// `future.get(timeout_ms, MILLISECONDS)`. Raises `JniError::Exception` with the
/// `TimeoutException`, `ExecutionException` or `CancellationException`.
/// Blocks this thread (the JNI lock is released while it waits); not for the
/// main thread unless the future is done.
pub fn future_get(
  future : JObject,
  timeout_ms : Int64,
) -> JObject? raise JniError {
  let unit = time_unit_milliseconds()
  let args = m_future_get.borrow_args(2)
  defer m_future_get.release_args()
  defer keepalive(unit)
  args.set_i64(0, timeout_ms)
  args.set_obj(1, unit)
  let value = m_future_get.invoke_obj(future, args)
  check_jni()
  value
}

///|
/// Suspend this `@async` task until `future` completes, then `future_get` it.
/// Cancelling the MoonBit task cancels the underlying Java `Future(true)`.
pub async fn future_await(future : JObject) -> JObject? {
  let box = CallBox::new()
  future_on_done(future, () => box.complete())
  defer (if !box.is_ready() && @async.is_being_cancelled() {
    let args = m_future_cancel.borrow_args(1)
    args.set_bool(0, true)
    ignore(m_future_cancel.invoke_bool(future, args))
    m_future_cancel.release_args()
    check_jni() catch {
      _ => ()
    }
  })
  box.wait()
  future_get(future, 0L)
}

///|
let f_empty_context : FieldCell = FieldCell::make(
  b"kotlin/coroutines/EmptyCoroutineContext", b"INSTANCE", b"Lkotlin/coroutines/EmptyCoroutineContext;",
  true,
)

///|
let m_suspended : MemberCell = MemberCell::make(
  b"kotlin/coroutines/intrinsics/IntrinsicsKt", b"getCOROUTINE_SUSPENDED", b"()Ljava/lang/Object;",
  true,
)

///|
let f_failure : FieldCell = FieldCell::make(
  b"kotlin/Result$Failure", b"exception", b"Ljava/lang/Throwable;", false,
)

///|
let m_class_name : MemberCell = MemberCell::make(
  b"java/lang/Class", b"getName", b"()Ljava/lang/String;", false,
)

///|
fn class_name_of(obj : JObject) -> String {
  match get_object_class(obj) {
    None => ""
    Some(cls) =>
      match m_class_name.invoke_obj(cls, Args::make(0)) {
        Some(name) => name.as_string()
        None => ""
      }
  }
}

///|
/// A pending suspend call: the `Continuation` passed to Kotlin and where its
/// `resumeWith` lands.
priv struct Suspension {
  box : CallBox
  slot : @ref.Ref[JObject?]
  continuation : JObject
  first : JObject?
}

///|
fn start_suspend(call : (JObject) -> JObject? raise) -> Suspension raise {
  let box = CallBox::new()
  let slot : @ref.Ref[JObject?] = @ref.Ref(None)
  let continuation = implement([b"kotlin/coroutines/Continuation"], (name, args) => {
    if name == "getContext" {
      f_empty_context.get_static_obj()
    } else if name == "resumeWith" {
      slot.val = match args.get(0) {
        Some(value) => value
        None => None
      }
      box.complete()
      None
    } else {
      None
    }
  })
  let first = call(continuation)
  { box, slot, continuation, first, }
}

///|
/// `kotlin.Result` as it reaches `resumeWith`: the value, or a
/// `Result$Failure` whose exception becomes `JniError::Exception`.
fn finish_suspend(s : Suspension, resumed : Bool) -> JObject? raise JniError {
  keepalive(s.continuation)
  let value = if resumed { s.slot.val } else { s.first }
  match value {
    Some(obj) if class_name_of(obj) == "kotlin.Result$Failure" =>
      match f_failure.get_obj(obj) {
        Some(ex) => raise Exception(ex)
        None => raise Missing
      }
    other => other
  }
}

///|
fn is_suspended(value : JObject?) -> Bool {
  match (value, m_suspended.invoke_static_obj(Args::make(0))) {
    (Some(obj), Some(marker)) => obj == marker
    _ => false
  }
}

///|
/// Call a Kotlin `suspend` function and block until it returns. `call` gets the
/// `Continuation` to pass as the function's last JVM argument and returns what
/// the JVM call returned. A Kotlin exception raises `JniError::Exception`; no
/// result within `timeout_ms` raises `Missing`. The coroutine runs with
/// `EmptyCoroutineContext` (kotlinx resumes it on its own threads), so do not call
/// this on the main thread with a main-dispatcher function.
pub fn call_suspend(
  call : (JObject) -> JObject? raise,
  timeout_ms : Int32,
) -> JObject? raise {
  let s = start_suspend(call)
  if !is_suspended(s.first) {
    return finish_suspend(s, false)
  }
  if jni_call_box_wait_ms(s.box, timeout_ms) == 0 {
    raise Missing
  }
  finish_suspend(s, true)
}

///|
/// `call_suspend` for an `@async` task: suspends the task, not the thread.
pub async fn await_suspend(call : (JObject) -> JObject? raise) -> JObject? {
  let s = start_suspend(call)
  if !is_suspended(s.first) {
    return finish_suspend(s, false)
  }
  errdefer {
    keepalive(s.continuation)
    s.slot.val = None
  }
  s.box.wait()
  finish_suspend(s, true)
}

///|
/// Block (JNI lock released) until `box` completes or `timeout_ms` passes
/// (`-1`: no limit). 1 when complete.
#borrow(box)
extern "C" fn jni_call_box_wait_ms(box : CallBox, timeout_ms : Int32) -> Int32 = "jni_call_box_wait_ms"
