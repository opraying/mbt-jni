///|
/// Android system async bridges (`CompletableFuture` / `CompletionStage`,
/// `OutcomeReceiver`, Kotlin `Flow<T>`) and `ParcelFileDescriptor` native fd
/// handoff helpers.
///
/// - **Overlay**: raii-async

///|
let m_when_complete : MemberCell = MemberCell::make(
  b"java/util/concurrent/CompletionStage", b"whenComplete", b"(Ljava/util/function/BiConsumer;)Ljava/util/concurrent/CompletionStage;",
  false,
)

///|
let m_throwable_get_cause : MemberCell = MemberCell::make(
  b"java/lang/Throwable", b"getCause", b"()Ljava/lang/Throwable;", false,
)

///|
let m_flow_collect : MemberCell = MemberCell::make(
  b"kotlinx/coroutines/flow/Flow", b"collect", b"(Lkotlinx/coroutines/flow/FlowCollector;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
  false,
)

///|
let f_kotlin_unit : FieldCell = FieldCell::make(
  b"kotlin/Unit", b"INSTANCE", b"Lkotlin/Unit;", true,
)

///|
let m_cancellation_exception_new : MemberCell = MemberCell::make(
  b"java/util/concurrent/CancellationException", b"<init>", b"(Ljava/lang/String;)V",
  false,
)

///|
let m_pfd_detach : MemberCell = MemberCell::make(
  b"android/os/ParcelFileDescriptor", b"detachFd", b"()I", false,
)

///|
let m_pfd_get : MemberCell = MemberCell::make(
  b"android/os/ParcelFileDescriptor", b"getFd", b"()I", false,
)

///|
let m_pfd_adopt : MemberCell = MemberCell::make(
  b"android/os/ParcelFileDescriptor", b"adoptFd", b"(I)Landroid/os/ParcelFileDescriptor;",
  true,
)

///|
let m_pfd_close : MemberCell = MemberCell::make(
  b"android/os/ParcelFileDescriptor", b"close", b"()V", false,
)

///|
fn require_android() -> Unit raise JniError {
  if !is_android() {
    raise JniError::unavailable()
  }
}

///|
fn cancel_java_future(future : JObject) -> Unit {
  let args = m_future_cancel.borrow_args(1)
  defer m_future_cancel.release_args()
  args.set_bool(0, true)
  ignore(m_future_cancel.invoke_bool(future, args))
  check_jni() catch {
    _ => ()
  }
}

///|
fn unwrap_future_throwable(ex : JObject) -> JObject {
  let mut cur = ex
  let mut depth = 0
  while depth < 8 &&
        (
          jni_is_instance(cur, b"java/util/concurrent/CompletionException") != 0 ||
          jni_is_instance(cur, b"java/util/concurrent/ExecutionException") != 0
        ) {
    match m_throwable_get_cause.invoke_obj(cur, Args::make(0)) {
      Some(cause) => {
        cur = cause
        depth = depth + 1
      }
      None => break
    }
  }
  cur
}

///|
fn make_cancellation_error() -> JniError {
  match jstring("flow collection cancelled") {
    None => JniError::cancelled()
    Some(msg) => {
      let args = m_cancellation_exception_new.borrow_args(1)
      defer m_cancellation_exception_new.release_args()
      defer keepalive(msg)
      args.set_obj(0, msg)
      match m_cancellation_exception_new.invoke_new(args) {
        Some(ex) => Exception(ex)
        None => {
          check_jni() catch {
            _ => ()
          }
          JniError::cancelled()
        }
      }
    }
  }
}

///|
/// Attach a non-blocking completion callback to a Java `CompletionStage` /
/// `CompletableFuture` via `CompletionStage.whenComplete(BiConsumer)`.
/// `on_done` receives `(value, throwable)` on the completing thread (or
/// immediately if `stage` is already complete).
pub fn completable_on_done(
  stage : JObject,
  on_done : (JObject?, JObject?) -> Unit,
) -> Unit raise JniError {
  require_android()
  let consumer = implement([b"java/util/function/BiConsumer"], fn(name, args) {
    if name == "accept" {
      let value = match args.get(0) {
        Some(v) => v
        None => None
      }
      let err = match args.get(1) {
        Some(e) => e
        None => None
      }
      on_done(value, err)
    }
    None
  })
  let args = m_when_complete.borrow_args(1)
  defer m_when_complete.release_args()
  defer keepalive(consumer)
  args.set_obj(0, consumer)
  ignore(m_when_complete.invoke_obj(stage, args))
  check_jni()
}

///|
/// Suspend this `@async` task until `future` (`CompletionStage` /
/// `CompletableFuture`) completes without blocking an OS thread.
/// Cancelling the MoonBit task cancels the underlying `Future(true)`.
/// Unwraps `CompletionException` / `ExecutionException` causes before raising
/// `JniError::Exception`.
pub async fn completable_await(future : JObject) -> JObject? {
  require_android()
  let box = CallBox::new()
  let result_slot : @ref.Ref[JObject?] = @ref.Ref(None)
  let error_slot : @ref.Ref[JObject?] = @ref.Ref(None)
  completable_on_done(future, fn(value, err) {
    result_slot.val = value
    error_slot.val = err
    box.complete()
    jni_async_wake()
  })
  defer (if !box.is_ready() && @async.is_being_cancelled() {
    if jni_is_instance(future, b"java/util/concurrent/Future") != 0 {
      cancel_java_future(future)
    }
  })
  box.wait()
  match error_slot.val {
    Some(ex) => raise Exception(unwrap_future_throwable(ex))
    None => result_slot.val
  }
}

///|
/// Unified awaiter for any Java future type:
/// - `java.util.concurrent.CompletionStage` -> `completable_await`
/// - `com.google.common.util.concurrent.ListenableFuture` -> `future_await`
/// - Any other `java.util.concurrent.Future` -> `run_blocking` over
///   `future_get(future, 86400000L)`, calling `Future.cancel(true)` if the
///   MoonBit task is cancelled while waiting.
pub async fn await_java_future(future : JObject) -> JObject? {
  require_android()
  if jni_is_instance(future, b"java/util/concurrent/CompletionStage") != 0 {
    return completable_await(future)
  }
  if jni_is_instance(
      future, b"com/google/common/util/concurrent/ListenableFuture",
    ) !=
    0 {
    return future_await(future)
  }
  let finished = @ref.Ref(false)
  defer (if !finished.val && @async.is_being_cancelled() {
    cancel_java_future(future)
  })
  let value = run_blocking(fn() -> JObject? raise JniError {
    future_get(future, 86400000L)
  })
  finished.val = true
  value
}

///|
/// Create an `android.os.OutcomeReceiver<R, E>` proxy (API 31+) dispatching
/// `onResult` and `onError` into MoonBit closures. Raises an unavailable
/// `JniError` below API 31 or on non-Android hosts.
pub fn outcome_receiver(
  on_result : (JObject?) -> Unit,
  on_error : (JObject) -> Unit,
) -> JObject raise JniError {
  require_android()
  require_api(31)
  implement([b"android/os/OutcomeReceiver"], fn(name, args) {
    if name == "onResult" {
      let value = match args.get(0) {
        Some(v) => v
        None => None
      }
      on_result(value)
    } else if name == "onError" {
      match args.get(0) {
        Some(Some(err)) => on_error(err)
        _ => ()
      }
    }
    None
  })
}

///|
/// Create an `android.os.OutcomeReceiver<R, E>` (API 31+), pass it to `start`,
/// and suspend the current `@async` task until `onResult` or `onError` fires.
/// `onError` propagates as `JniError::Exception`.
pub async fn await_outcome(start : (JObject) -> Unit raise) -> JObject? {
  require_android()
  require_api(31)
  let box = CallBox::new()
  let settled = @ref.Ref(false)
  let result_slot : @ref.Ref[JObject?] = @ref.Ref(None)
  let error_slot : @ref.Ref[JObject?] = @ref.Ref(None)
  let receiver = outcome_receiver(
    fn(value) {
      if !settled.val {
        settled.val = true
        result_slot.val = value
        box.complete()
        jni_async_wake()
      }
    },
    fn(err) {
      if !settled.val {
        settled.val = true
        error_slot.val = Some(err)
        box.complete()
        jni_async_wake()
      }
    },
  )
  defer keepalive(receiver)
  start(receiver)
  box.wait()
  match error_slot.val {
    Some(ex) => raise Exception(ex)
    None => result_slot.val
  }
}

///|
/// Collect a Kotlin `kotlinx.coroutines.flow.Flow<T>` asynchronously.
/// Creates a `FlowCollector` proxy returning `kotlin.Unit.INSTANCE` while active,
/// or raising a `CancellationException` once the returned `Subscription` is
/// cancelled. Invokes `on_item` for each emitted value, `on_error` on failure
/// (excluding normal user cancellation), and `on_complete` on normal completion.
pub fn flow_collect(
  flow : JObject,
  on_item : (JObject?) -> Unit,
  on_error? : (JniError) -> Unit,
  on_complete? : () -> Unit,
) -> Subscription raise JniError {
  require_android()
  if !member_available(
      b"kotlinx/coroutines/flow/Flow", b"collect", b"(Lkotlinx/coroutines/flow/FlowCollector;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
      false,
    ) ||
    !member_available(
      b"kotlinx/coroutines/flow/FlowCollector", b"emit", b"(Ljava/lang/Object;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
      false,
    ) ||
    !field_available(b"kotlin/Unit", b"INSTANCE", b"Lkotlin/Unit;", true) {
    raise JniError::unavailable()
  }
  let unit = match f_kotlin_unit.get_static_obj() {
    Some(u) => u
    None => {
      check_jni()
      raise Missing
    }
  }
  let active = @ref.Ref(true)
  let finished = @ref.Ref(false)
  let finish_ok = fn() {
    if !finished.val {
      finished.val = true
      active.val = false
      match on_complete {
        Some(cb) => cb()
        None => ()
      }
    }
  }
  let finish_err = fn(err : JniError) {
    if !finished.val {
      finished.val = true
      let was_cancelled = !active.val
      active.val = false
      if was_cancelled && err.is_cancelled() {
        return
      }
      match on_error {
        Some(cb) => cb(err)
        None => ()
      }
    }
  }
  let collector = implement([b"kotlinx/coroutines/flow/FlowCollector"], (
    name,
    args,
  ) => {
    if name == "emit" {
      if !active.val {
        raise make_cancellation_error()
      }
      let item = match args.get(0) {
        Some(v) => v
        None => None
      }
      on_item(item)
      if !active.val {
        raise make_cancellation_error()
      }
      Some(unit)
    } else {
      None
    }
  })
  let continuation = implement([b"kotlin/coroutines/Continuation"], fn(
    name,
    args,
  ) {
    if name == "getContext" {
      f_empty_context.get_static_obj()
    } else if name == "resumeWith" {
      let value = match args.get(0) {
        Some(v) => v
        None => None
      }
      match value {
        Some(obj) if class_name_of(obj) == "kotlin.Result$Failure" =>
          match f_failure.get_obj(obj) {
            Some(ex) => finish_err(Exception(ex))
            None => finish_err(Missing)
          }
        _ => finish_ok()
      }
      None
    } else {
      None
    }
  })
  jni_async_spawn(fn(call) { call() }, fn() {
    if !active.val {
      finished.val = true
      return
    }
    let args = m_flow_collect.borrow_args(2)
    defer m_flow_collect.release_args()
    defer keepalive(collector)
    defer keepalive(continuation)
    args.set_obj(0, collector)
    args.set_obj(1, continuation)
    let first = m_flow_collect.invoke_obj(flow, args)
    let err : JniError? = try {
      check_jni()
      None
    } catch {
      e => Some(e)
    }
    match err {
      Some(e) => finish_err(e)
      None =>
        if !is_suspended(first) {
          match first {
            Some(obj) if class_name_of(obj) == "kotlin.Result$Failure" =>
              match f_failure.get_obj(obj) {
                Some(ex) => finish_err(Exception(ex))
                None => finish_err(Missing)
              }
            _ => finish_ok()
          }
        }
    }
  })
  Subscription::with_active(fn() { active.val = false }, fn() {
    active.val && !finished.val
  })
}

///|
/// Bridge a Kotlin `kotlinx.coroutines.flow.Flow<T>` into a bounded MoonBit
/// `AsyncQueue[JObject?]`, closing the queue on completion, error, or cancel.
pub fn flow_to_queue(
  flow : JObject,
  capacity~ : Int32 = 64,
) -> (AsyncQueue[JObject?], Subscription) raise JniError {
  let eff_cap = if capacity < 1 { 1 } else { capacity }
  let q : AsyncQueue[JObject?] = AsyncQueue::bounded(eff_cap)
  let sub_ref : @ref.Ref[Subscription?] = @ref.Ref(None)
  let inner = flow_collect(
    flow,
    fn(item) {
      let ok = q.try_put(item) catch {
        _ => {
          match sub_ref.val {
            Some(s) => s.cancel()
            None => ()
          }
          false
        }
      }
      if ok {
        jni_async_wake()
      }
    },
    on_error=fn(_err) {
      q.close()
      jni_async_wake()
    },
    on_complete=fn() {
      q.close()
      jni_async_wake()
    },
  )
  let wrapped = Subscription::with_active(
    fn() {
      inner.cancel()
      q.close()
      jni_async_wake()
    },
    fn() { inner.is_active() },
  )
  sub_ref.val = Some(wrapped)
  (q, wrapped)
}

///|
/// `ParcelFileDescriptor.detachFd()`: transfers ownership of the underlying
/// native POSIX file descriptor to the caller.
pub fn parcel_fd_detach(pfd : JObject) -> Int32 raise JniError {
  require_android()
  let fd = m_pfd_detach.invoke_i32(pfd, Args::make(0))
  check_jni()
  fd
}

///|
/// `ParcelFileDescriptor.getFd()`: returns the native POSIX file descriptor
/// while `ParcelFileDescriptor` retains ownership.
pub fn parcel_fd_get(pfd : JObject) -> Int32 raise JniError {
  require_android()
  let fd = m_pfd_get.invoke_i32(pfd, Args::make(0))
  check_jni()
  fd
}

///|
/// `ParcelFileDescriptor.adoptFd(int)`: takes ownership of a native POSIX file
/// descriptor and wraps it in a new `ParcelFileDescriptor`.
pub fn parcel_fd_adopt(fd : Int32) -> JObject raise JniError {
  require_android()
  if fd < 0 {
    raise Missing
  }
  let args = m_pfd_adopt.borrow_args(1)
  defer m_pfd_adopt.release_args()
  args.set_i32(0, fd)
  let pfd = m_pfd_adopt.invoke_static_obj(args)
  check_jni()
  match pfd {
    Some(obj) => obj
    None => raise Missing
  }
}

///|
/// `ParcelFileDescriptor.close()`: closes the underlying file descriptor.
pub fn parcel_fd_close(pfd : JObject) -> Unit raise JniError {
  require_android()
  m_pfd_close.invoke_void(pfd, Args::make(0))
  check_jni()
}
