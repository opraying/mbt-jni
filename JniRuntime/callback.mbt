///|
/// Pins `handler` behind one native handle (`MbtHandler.nativeInvoke`).
/// A `raise` from `handler` becomes a Java `RuntimeException`.
fn pin_named(handler : (String, Array[JObject?]) -> JObject? raise) -> Int64 {
  let adapted = fn(name : String, packed : FixedArray[Int64]) -> NullableObject {
    let args : Array[JObject?] = []
    let mut i = 0
    while i < packed.length() {
      let bits = packed[i]
      if bits == 0 {
        args.push(None)
      } else {
        args.push(Some(jni_bits_object(bits)))
      }
      i = i + 1
    }
    try {
      match handler(name, args) {
        Some(obj) => jni_as_nullable(obj)
        None => jni_nullable_null()
      }
    } catch {
      caught => {
        jni_note_raise(caught.to_string())
        jni_nullable_null()
      }
    }
  }
  jni_pin_handler(fn(call, name, packed) { call(name, packed) }, adapted)
}

///|
fn implement_with(
  interfaces : Array[Bytes],
  handler : (String, Array[JObject?]) -> JObject? raise?,
  with_sig : Bool,
) -> JObject raise JniError {
  let handle = pin_named((name, args) => handler(name, args))
  if interfaces.length() == 0 {
    jni_release_handler(handle)
    raise Missing
  }
  let held : Array[JObject] = []
  let mut i = 0
  while i < interfaces.length() {
    match find_class(interfaces[i]) {
      Some(cls) => held.push(cls)
      None => {
        jni_release_handler(handle)
        raise Missing
      }
    }
    i = i + 1
  }
  let raw = if with_sig {
    jni_new_proxy_sig(handle, held, held.length())
  } else {
    jni_new_proxy(handle, held, held.length())
  }
  match adopt_object(raw) {
    Some(proxy) => proxy
    None => {
      jni_release_handler(handle)
      check_jni()
      raise Missing
    }
  }
}

///|
/// Interfaces only. `handler` sees the method name and its arguments.
/// A `raise` becomes a Java `RuntimeException` from `InvocationHandler.invoke`.
/// The closure stays alive until the proxy is collected.
pub fn implement(
  interfaces : Array[Bytes],
  handler : (String, Array[JObject?]) -> JObject? raise?,
) -> JObject raise JniError {
  implement_with(interfaces, handler, false)
}

///|
/// Interfaces only. Like `implement`, except `handler` sees `"name(params)ret"`
/// (`Method` name plus JVM descriptor) to disambiguate overloaded interface methods,
/// and `java.lang.Object` methods (`equals`, `hashCode`, `toString`) are always
/// handled in Java even when re-declared abstract in an interface.
pub fn implement_sig(
  interfaces : Array[Bytes],
  handler : (String, Array[JObject?]) -> JObject? raise?,
) -> JObject raise JniError {
  implement_with(interfaces, handler, true)
}

///|
/// `java.lang.Runnable` whose `run` calls `f`.
pub fn runnable(f : () -> Unit) -> JObject raise JniError {
  implement(
    [b"java/lang/Runnable"],
    fn(name, _args) {
      if name == "run" {
        f()
      }
      None
    },
  )
}

///|
/// Handle to an active event listener or callback subscription.
/// Call `cancel()` to detach the listener (idempotent).
pub struct Subscription {
  priv mut cancel_fn : (() -> Unit)?
}

///|
/// Create a `Subscription` backed by `on_cancel`.
pub fn Subscription::new(on_cancel : () -> Unit) -> Subscription {
  { cancel_fn: Some(on_cancel) }
}

///|
/// Detach the underlying listener. Safe to call more than once.
pub fn Subscription::cancel(self : Subscription) -> Unit {
  match self.cancel_fn {
    Some(f) => {
      self.cancel_fn = None
      f()
    }
    None => ()
  }
}

///|
/// True until `cancel()` has run.
pub fn Subscription::is_active(self : Subscription) -> Bool {
  self.cancel_fn is Some(_)
}

///|
extern "C" fn jni_is_main_thread() -> Int = "jni_is_main_thread"

///|
/// True when running on Android's main Looper thread (or the host main thread).
pub fn is_main_thread() -> Bool {
  jni_is_main_thread() != 0
}

///|
/// Zero-sized token witnessing execution on the main / UI thread.
pub struct MainThreadMarker {
  priv _unit : Unit
}

///|
/// Obtain `Some(MainThreadMarker)` if and only if called on the main thread.
pub fn MainThreadMarker::obtain() -> MainThreadMarker? {
  if is_main_thread() {
    Some({ _unit: () })
  } else {
    None
  }
}

///|
/// Obtain `MainThreadMarker` on the main thread or abort if called off it.
pub fn MainThreadMarker::assert_main() -> MainThreadMarker {
  match MainThreadMarker::obtain() {
    Some(m) => m
    None => abort("MainThreadMarker::assert_main called off the main thread")
  }
}

///|
/// Execute synchronous `f` on the main thread with a verified `MainThreadMarker`.
pub fn[X] MainThreadMarker::run_on_main(
  f : (MainThreadMarker) -> X raise?,
) -> X raise? {
  f(MainThreadMarker::assert_main())
}

///|
/// Execute `f` on the main thread with a `MainThreadMarker` and await its result.
/// When already on the main thread, runs synchronously; otherwise dispatches
/// onto Android's main Looper via `dispatch_main` and suspends on `CallBox`.
pub async fn[X] MainThreadMarker::run_on_main_async(
  f : (MainThreadMarker) -> X raise,
) -> X {
  if is_main_thread() {
    return f({ _unit: () })
  }
  let box = CallBox::new()
  let slot : @ref.Ref[Result[X, Error]?] = @ref.Ref(None)
  dispatch_main(fn() {
    let res : Result[X, Error] = try Ok(f({ _unit: () })) catch {
      e => Err(e)
    }
    slot.val = Some(res)
    box.complete()
    jni_async_wake()
  })
  box.wait()
  match slot.val {
    Some(Ok(v)) => v
    Some(Err(e)) => raise e
    None => raise Missing
  }
}

///|
/// Schedule `f` to run on `Handler(Looper.getMainLooper()).post(...)`.
/// Safe from any thread; non-blocking.
pub fn dispatch_main(f : () -> Unit) -> Unit {
  let task = runnable(f) catch { _ => return }
  jni_post_main(task)
  check_jni() catch { _ => () }
}

///|
/// `Handler(Looper.getMainLooper()).post(runnable(f))`.
#deprecated("Use dispatch_main instead")
pub fn run_on_main(f : () -> Unit) -> Unit raise JniError {
  let task = runnable(f)
  jni_post_main(task)
  check_jni()
}

///|
/// Runs `main` on the process async thread. The thread is started once;
/// a later call is ignored.
let parked_main : @ref.Ref[(async () -> Unit)?] = @ref.Ref(None)

///|
struct GilLoop {
  _unit : Unit
}

///|
fn GilLoop::new() -> GilLoop {
  { _unit: () }
}

///|
/// `poll` blocks in C with the JNI GIL released, so a UI-thread callback
/// can run while an async task sits in `CallBox::wait`.
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with poll(
  _self,
  timeout?,
) {
  let ms : Int32 = match timeout {
    Some(wait) => wait
    None => -1
  }
  jni_async_poll(ms)
}

///|
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with get_wakeup_callback_for_foreign_thread(
  _self,
) {
  fn() { jni_async_wake() }
}

///|
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with terminate(
  _self,
) {
  jni_async_stop()
}

///|
pub extend GilLoop with @external_loop_integration.ExternalEventLoop::{
  poll,
  get_wakeup_callback_for_foreign_thread,
  terminate,
}

///|
/// Prepare this thread's `@async` loop so `poll` releases the JNI GIL.
pub fn prepare_async_thread() -> Unit {
  jni_async_loop_init()
  @async.set_external_event_loop(GilLoop::new())
}

///|
fn async_thread_main() -> Unit {
  prepare_async_thread()
  match parked_main.val {
    None => ()
    Some(main) => @async.run_async_main(main)
  }
}

///|
/// Run `main` on the process async thread. The thread is started once;
/// a later call is ignored, and `main` from that call does not run.
pub fn run_async(main : async () -> Unit) -> Unit {
  if jni_async_claim() == 0 {
    return
  }
  parked_main.val = Some(main)
  jni_async_spawn(fn(call) { call() }, async_thread_main)
}

///|
/// Runs `main` on the process async thread.
#deprecated("Use run_async instead")
pub fn start_async(main : async () -> Unit) -> Unit {
  run_async(main)
}

///|
extern "C" fn jni_bits_object(bits : Int64) -> JObject = "jni_bits_object"

///|
/// Owned, not borrowed: the handler's return value moves into C, which
/// keeps it alive until `native_invoke` has made the local reference.
#owned(obj)
extern "C" fn jni_as_nullable(obj : JObject) -> NullableObject = "jni_as_nullable"

///|
extern "C" fn jni_nullable_null() -> NullableObject = "jni_nullable_null"

///|
#borrow(text)
extern "C" fn jni_note_raise(text : String) -> Unit = "jni_note_raise"

///|
#borrow(closure)
extern "C" fn jni_pin_handler(
  invoke : FuncRef[(
    (String, FixedArray[Int64]) -> NullableObject,
    String,
    FixedArray[Int64],
  ) -> NullableObject],
  closure : (String, FixedArray[Int64]) -> NullableObject,
) -> Int64 = "jni_pin_handler"

///|
extern "C" fn jni_release_handler(handle : Int64) -> Unit = "jni_release_handler"

///|
#borrow(classes)
extern "C" fn jni_new_proxy(
  handle : Int64,
  classes : Array[JObject],
  n : Int,
) -> NullableObject = "jni_new_proxy"

///|
#borrow(classes)
extern "C" fn jni_new_proxy_sig(
  handle : Int64,
  classes : Array[JObject],
  n : Int,
) -> NullableObject = "jni_new_proxy_sig"

///|
#borrow(task)
extern "C" fn jni_post_main(task : JObject) -> Unit = "jni_post_main"

///|
extern "C" fn jni_handler_count() -> Int = "jni_handler_count"

///|
extern "C" fn jni_async_claim() -> Int = "jni_async_claim"

///|
#borrow(closure)
extern "C" fn jni_async_spawn(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_async_spawn"

///|
#borrow(closure, box)
extern "C" fn jni_async_spawn_box(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
  box : CallBox,
) -> Unit = "jni_async_spawn_box"

///|
extern "C" fn jni_async_loop_init() -> Unit = "jni_async_loop_init"

///|
extern "C" fn jni_async_poll(timeout_ms : Int32) -> Unit = "jni_async_poll"

///|
extern "C" fn jni_async_wake() -> Unit = "jni_async_wake"

///|
extern "C" fn jni_async_stop() -> Unit = "jni_async_stop"

///|
/// A `NewWeakGlobalRef`. `upgrade` is `None` after the referent is collected.
pub type JWeak

///|
#borrow(obj)
extern "C" fn jni_weak_new(obj : JObject) -> JWeak = "jni_weak_new"

///|
#borrow(weak)
extern "C" fn jni_weak_upgrade(weak : JWeak) -> NullableObject = "jni_weak_upgrade"

///|
/// `NewWeakGlobalRef(obj)`.
pub fn JWeak::new(obj : JObject) -> JWeak {
  jni_weak_new(obj)
}

///|
/// A strong reference, or `None` once the referent is collected.
pub fn JWeak::upgrade(self : JWeak) -> JObject? {
  adopt_object(jni_weak_upgrade(self))
}

///|
#borrow(weak)
extern "C" fn jni_weak_cleared(weak : JWeak) -> Int = "jni_weak_cleared"

///|
/// True once the referent of `weak` is collected.
pub fn weak_cleared(weak : JWeak) -> Bool {
  jni_weak_cleared(weak) != 0
}

///|
extern "C" fn jni_live_globals() -> Int = "jni_live_globals"

///|
/// Live callback handlers. For leak tests.
pub fn handler_count() -> Int {
  jni_handler_count()
}

///|
/// Global refs this runtime holds. For leak tests.
pub fn live_globals() -> Int {
  jni_live_globals()
}