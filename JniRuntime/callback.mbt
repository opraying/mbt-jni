///|
fn note_callback_error(caught : Error) -> Unit {
  match caught {
    JniError::Exception(_) as jerr =>
      match jerr.throwable() {
        Some(ex) => jni_note_raise_obj(ex)
        None => jni_note_raise(jerr.to_string())
      }
    other => jni_note_raise(other.to_string())
  }
}

///|
/// Pins `handler` behind one native handle (`MbtHandler.nativeInvoke`).
/// A `raise` from `handler` rethrows the original Java `Throwable` when it is
/// a `JniError::Exception`, or throws a `RuntimeException` with the error text.
fn pin_named(handler : (String, Array[JObject?]) -> JObject? raise) -> Int64 {
  let adapted = fn(
    name : String,
    packed : FixedArray[Int64],
  ) -> NullableObject {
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
        note_callback_error(caught)
        jni_nullable_null()
      }
    }
  }
  jni_pin_handler(fn(call, name, packed) { call(name, packed) }, adapted)
}

///|
fn implement_with(
  interfaces : ArrayView[Bytes],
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
  let fixed = FixedArray::from_array(held[:])
  let raw = if with_sig {
    jni_new_proxy_sig(handle, fixed, fixed.length())
  } else {
    jni_new_proxy(handle, fixed, fixed.length())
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
  interfaces : ArrayView[Bytes],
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
  interfaces : ArrayView[Bytes],
  handler : (String, Array[JObject?]) -> JObject? raise?,
) -> JObject raise JniError {
  implement_with(interfaces, handler, true)
}

///|
/// `java.lang.Runnable` whose `run` calls `f`.
pub fn runnable(f : () -> Unit) -> JObject raise JniError {
  implement([b"java/lang/Runnable"], fn(name, _args) {
    if name == "run" {
      f()
    }
    None
  })
}

///|
/// Handle to an active event listener or callback subscription.
/// Call `cancel()` to detach the listener (idempotent).
pub struct Subscription {
  priv mut cancel_fn : (() -> Unit)?
  priv active_fn : () -> Bool
}

///|
/// Create a `Subscription` backed by `on_cancel`.
pub fn Subscription::new(on_cancel : () -> Unit) -> Subscription {
  { cancel_fn: Some(on_cancel), active_fn: fn() { true }, }
}

///|
/// Create a `Subscription` backed by `on_cancel` and an external `is_active` probe.
pub fn Subscription::with_active(
  on_cancel : () -> Unit,
  is_active : () -> Bool,
) -> Subscription {
  { cancel_fn: Some(on_cancel), active_fn: is_active, }
}

///|
/// Return an already-cancelled, no-op `Subscription`.
pub fn Subscription::empty() -> Subscription {
  { cancel_fn: None, active_fn: fn() { false }, }
}

///|
/// Combine multiple `Subscription`s so cancelling the composite cancels every child.
pub fn Subscription::combine(subs : ArrayView[Subscription]) -> Subscription {
  let copy = subs.to_owned()
  Subscription::with_active(
    fn() {
      for sub in copy {
        sub.cancel()
      }
    },
    fn() { copy.iter().any(fn(sub) { sub.is_active() }) },
  )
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
/// True until `cancel()` has run and `is_active()` still holds.
pub fn Subscription::is_active(self : Subscription) -> Bool {
  self.cancel_fn is Some(_) && (self.active_fn)()
}

///|
/// Lock-free main-loop waker safe to signal from any foreign/worker thread.
/// On Android, uses an `eventfd` attached to the main `ALooper`; `wake()`
/// never acquires the `JniRuntime` GIL, calls JNI, or allocates on MoonBit heap.
/// Zero-GIL: a waker registers no GIL source (`gil_source_count()` is
/// unchanged); `on_wake` runs on the main looper thread.
pub type MainLoopWaker

///|
priv struct WakerBox {
  handler : () -> Unit
}

///|
#borrow(box)
extern "C" fn jni_waker_new(
  invoke : FuncRef[(WakerBox) -> Unit],
  box : WakerBox,
) -> MainLoopWaker = "jni_waker_new"

///|
/// Signal the main loop to invoke `on_wake`. Safe on a thread keeping `waker`
/// alive; for foreign threads where `MainLoopWaker` could be dropped/GC'd
/// concurrently, call `retain_raw()` on the MoonBit thread and pass the raw
/// handle to `MainLoopWaker::wake_raw` / `MainLoopWaker::release_raw`.
#borrow(waker)
pub extern "C" fn MainLoopWaker::wake(waker : MainLoopWaker) -> Unit = "jni_waker_wake"

///|
/// Retain a raw refcounted native handle (`UInt64`) for lock-free cross-thread
/// wakeups. Every non-zero handle MUST eventually be released via
/// `MainLoopWaker::release_raw` (or `jni_waker_release_raw`).
#borrow(waker)
pub extern "C" fn MainLoopWaker::retain_raw(waker : MainLoopWaker) -> UInt64 = "jni_waker_retain_raw"

///|
/// Signal a raw waker handle from any thread without touching the MoonBit GC
/// heap, JNI, or the `JniRuntime` GIL.
pub extern "C" fn MainLoopWaker::wake_raw(raw : UInt64) -> Unit = "jni_waker_wake_raw"

///|
/// Release a raw waker handle obtained from `MainLoopWaker::retain_raw`.
pub extern "C" fn MainLoopWaker::release_raw(raw : UInt64) -> Unit = "jni_waker_release_raw"

///|
/// Address of the pure-C `void jni_waker_wake_raw_ptr(void *raw)` trampoline,
/// matching the `void (*)(void *)` ABI of raw C wakeup hooks such as hermes
/// `Runtime::set_wakeup_raw`. Use a `retain_raw` handle as the user data and
/// release it with `MainLoopWaker::release_raw` after uninstalling the hook.
pub extern "C" fn MainLoopWaker::wake_raw_fn_addr() -> UInt64 = "jni_waker_wake_raw_fn_addr"

///|
/// Live `JniRuntime` GIL sources (AnyThread callbacks: Java proxies / adapters,
/// spawned threads, off-main looper callbacks). `0` means MoonBit runs on the
/// lock-free single-thread path. MainOnly callbacks (`MainLoopWaker`, and
/// vsync / looper-fd / sensor callbacks registered on the main looper thread)
/// do not count.
pub extern "C" fn gil_source_count() -> Int64 = "jni_gil_source_count"

///|
/// MainOnly callbacks that ran off the main looper thread while no GIL source
/// was live (always `0` on the host). Set `JNI_AFFINITY_ABORT=1` to abort on
/// the first violation instead.
pub extern "C" fn affinity_violation_count() -> Int64 = "jni_affinity_violations"

///|
#borrow(waker)
extern "C" fn jni_waker_is_active(waker : MainLoopWaker) -> Int32 = "jni_waker_is_active"

///|
#borrow(waker)
extern "C" fn jni_waker_close(waker : MainLoopWaker) -> Unit = "jni_waker_close"

///|
extern "C" fn jni_waker_drain_host() -> Int32 = "jni_waker_drain_host"

///|
/// Create a lock-free `MainLoopWaker` that invokes `on_wake` on the main thread.
pub fn MainLoopWaker::new(on_wake : () -> Unit) -> MainLoopWaker {
  let box : WakerBox = { handler: on_wake, }
  jni_waker_new(fn(b) { (b.handler)() }, box)
}

///|
/// True until `close()` has run.
pub fn MainLoopWaker::is_active(self : MainLoopWaker) -> Bool {
  jni_waker_is_active(self) != 0
}

///|
/// Detach from the main looper and release the callback (idempotent).
pub fn MainLoopWaker::close(self : MainLoopWaker) -> Unit {
  jni_waker_close(self)
}

///|
/// Return a `Subscription` whose `cancel()` calls `self.close()`.
pub fn MainLoopWaker::to_subscription(self : MainLoopWaker) -> Subscription {
  Subscription::with_active(fn() { self.close() }, fn() { self.is_active() })
}

///|
/// Host-only test helper: invoke callbacks for all pending host wakers and
/// return the number of callbacks fired. Returns `0` on Android.
pub fn drain_wakers() -> Int32 {
  jni_waker_drain_host()
}

///|
extern "C" fn jni_is_main_thread() -> Int32 = "jni_is_main_thread"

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
    Some({ _unit: (), })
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
    return f({ _unit: (), })
  }
  let box = CallBox::new()
  let slot : @ref.Ref[Result[X, Error]?] = @ref.Ref(None)
  dispatch_main(fn() {
    let res : Result[X, Error] = Ok(f({ _unit: (), })) catch { e => Err(e) }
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
  check_jni() catch {
    _ => ()
  }
}

///|
/// True when running on Android (NDK/JNI runtime active), false on host.
pub fn is_android() -> Bool {
  jni_ndk_supported() != 0
}

///|
/// Schedule `f` on Android's main Looper after `ms` milliseconds.
/// When `once` is `false`, repeats every `ms` milliseconds until `cancel()`.
/// On non-Android hosts without a JVM, returns a safe cancellable `Subscription`.
pub fn on_timeout(
  ms : Int32,
  f : () -> Unit,
  once~ : Bool = true,
) -> Subscription {
  let delay_ms : Int64 = if ms < 0 { 0L } else { ms.to_int64() }
  let active = @ref.Ref(true)
  if !is_android() {
    return Subscription::with_active(fn() { active.val = false }, fn() {
      active.val
    })
  }
  match adopt_object(jni_main_handler_new()) {
    None =>
      Subscription::with_active(fn() { active.val = false }, fn() { active.val })
    Some(handler) => {
      // Hold only a JWeak inside the Runnable closure so there is no Perceus RC
      // cycle (task -> closure -> weak_slot -> JWeak(task)). The strong JObject
      // reference lives only in the returned Subscription's cancel closure and
      // in Android's Handler MessageQueue while scheduled.
      let weak_slot : @ref.Ref[JWeak?] = @ref.Ref(None)
      let task = runnable(fn() {
        if !active.val {
          return
        }
        f()
        if once {
          active.val = false
          weak_slot.val = None
        } else if active.val {
          match weak_slot.val {
            Some(w) =>
              match w.upgrade() {
                Some(t) => {
                  if jni_handler_post_delayed(handler, t, delay_ms) == 0 {
                    active.val = false
                    weak_slot.val = None
                  }
                  check_jni() catch {
                    _ => ()
                  }
                }
                None => {
                  active.val = false
                  weak_slot.val = None
                }
              }
            None => ()
          }
        }
      }) catch {
        _ => {
          active.val = false
          return Subscription::empty()
        }
      }
      weak_slot.val = Some(JWeak::new(task))
      if jni_handler_post_delayed(handler, task, delay_ms) == 0 {
        check_jni() catch {
          _ => ()
        }
        active.val = false
        weak_slot.val = None
        return Subscription::empty()
      }
      let strong_task : @ref.Ref[JObject?] = @ref.Ref(Some(task))
      Subscription::with_active(
        fn() {
          if active.val {
            active.val = false
            weak_slot.val = None
            match strong_task.val {
              Some(t) => {
                strong_task.val = None
                jni_handler_remove_callbacks(handler, t)
                check_jni() catch {
                  _ => ()
                }
              }
              None => ()
            }
          }
        },
        fn() { active.val },
      )
    }
  }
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
  { _unit: (), }
}

///|
/// `poll` blocks in C with the JNI GIL released, so a UI-thread callback
/// can run while an async task sits in `CallBox::wait`.
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with fn poll(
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
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with fn get_wakeup_callback_for_foreign_thread(
  _self,
) {
  fn() { jni_async_wake() }
}

///|
pub impl @external_loop_integration.ExternalEventLoop for GilLoop with fn terminate(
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
#borrow(obj)
extern "C" fn jni_note_raise_obj(obj : JObject) -> Unit = "jni_note_raise_obj"

///|
#borrow(closure)
extern "C" fn jni_pin_handler(
  invoke : FuncRef[
    ((String, FixedArray[Int64]) -> NullableObject, String, FixedArray[Int64]) -> NullableObject,
  ],
  closure : (String, FixedArray[Int64]) -> NullableObject,
) -> Int64 = "jni_pin_handler"

///|
extern "C" fn jni_release_handler(handle : Int64) -> Unit = "jni_release_handler"

///|
#borrow(classes)
extern "C" fn jni_new_proxy(
  handle : Int64,
  classes : FixedArray[JObject],
  n : Int32,
) -> NullableObject = "jni_new_proxy"

///|
#borrow(classes)
extern "C" fn jni_new_proxy_sig(
  handle : Int64,
  classes : FixedArray[JObject],
  n : Int32,
) -> NullableObject = "jni_new_proxy_sig"

///|
#borrow(task)
extern "C" fn jni_post_main(task : JObject) -> Unit = "jni_post_main"

///|
extern "C" fn jni_main_handler_new() -> NullableObject = "jni_main_handler_new"

///|
#borrow(handler, task)
extern "C" fn jni_handler_post_delayed(
  handler : JObject,
  task : JObject,
  delay_ms : Int64,
) -> Int32 = "jni_handler_post_delayed"

///|
#borrow(handler, task)
extern "C" fn jni_handler_remove_callbacks(
  handler : JObject,
  task : JObject,
) -> Unit = "jni_handler_remove_callbacks"

///|
extern "C" fn jni_handler_count() -> Int32 = "jni_handler_count"

///|
extern "C" fn jni_async_claim() -> Int32 = "jni_async_claim"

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
extern "C" fn jni_weak_cleared(weak : JWeak) -> Int32 = "jni_weak_cleared"

///|
/// True once the referent of `weak` is collected.
pub fn weak_cleared(weak : JWeak) -> Bool {
  jni_weak_cleared(weak) != 0
}

///|
extern "C" fn jni_live_globals() -> Int32 = "jni_live_globals"

///|
/// Live callback handlers. For leak tests.
pub fn handler_count() -> Int32 {
  jni_handler_count()
}

///|
/// Global refs this runtime holds. For leak tests.
pub fn live_globals() -> Int32 {
  jni_live_globals()
}
