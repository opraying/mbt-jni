///|
extern "C" fn jni_device_test_enabled() -> Int32 = "jni_device_test_enabled"

///|
#borrow(name)
extern "C" fn jni_test_find_app_class(name : Bytes) -> Int32 = "jni_test_find_app_class"

///|
extern "C" fn jni_test_nested_gil() -> Int32 = "jni_test_nested_gil"

///|
/// True when this binary is the Android runtime, not the host abort stub.
pub fn on_device() -> Bool {
  jni_device_test_enabled() != 0
}

///|
/// Find `name` (`java/lang/String` form) from a fresh pthread.
pub fn find_app_class_from_thread(name : Bytes) -> Bool {
  jni_test_find_app_class(name) != 0
}

///|
pub fn nested_gil_keeps_outer() -> Bool {
  jni_test_nested_gil() != 0
}

///|
/// Device-test helpers. Not part of the runtime.
pub fn rss_kb() -> Int64 {
  jni_rss_kb()
}

///|
extern "C" fn jni_rss_kb() -> Int64 = "jni_rss_kb"

///|
pub fn java_gc() -> Unit {
  jni_java_gc()
}

///|
pub fn sleep_ms(ms : Int) -> Unit {
  jni_sleep_ms(ms)
}

///|
extern "C" fn jni_now_ns() -> Int64 = "jni_now_ns"

///|
/// `CLOCK_MONOTONIC` in nanoseconds, for logged micro-benchmarks.
pub fn now_ns() -> Int64 {
  jni_now_ns()
}

///|
pub fn is_main_looper() -> Bool {
  jni_is_main_looper() != 0
}

///|
pub fn pump(timeout_ms : Int) -> Unit {
  jni_pump(timeout_ms)
}

///|
let armed : @ref.Ref[(() -> Unit)?] = @ref.Ref(None)

///|
pub fn arm_on_main(f : () -> Unit) -> Unit {
  armed.val = Some(f)
}

///|
fn fire_armed() -> Unit {
  try {
    match armed.val {
      Some(f) => @JniRuntime.run_on_main(f)
      None => ()
    }
  } catch {
    _ => ()
  }
}

///|
let waiting : @ref.Ref[@JniRuntime.CallBox?] = @ref.Ref(None)

///|
fn drive_body() -> Unit {
  @JniRuntime.prepare_async_thread()
  match waiting.val {
    None => ()
    Some(box) =>
      @async.run_async_main(() => {
        try {
          box.wait()
        } catch {
          _ => ()
        }
        jni_wait_mark_done()
      })
  }
}

///|
pub fn drive_wait(box : @JniRuntime.CallBox) -> Int {
  waiting.val = Some(box)
  jni_drive_wait(box)
}

///|
pub fn wait_finished() -> Bool {
  jni_wait_finished() != 0
}

///|
/// 1 when the posted MoonBit callback ran within 100ms of the async task blocking.
pub fn mark_waiting() -> Unit {
  jni_mark_waiting()
}

///|
pub fn ui_flag_set() -> Unit {
  jni_ui_flag_set()
}

///|
pub fn probe_ui_while_waiting(
  box : @JniRuntime.CallBox,
  task : @JniRuntime.JObject,
) -> Int {
  jni_probe_ui_while_waiting(box, task)
}

///|
fn init {
  jni_set_fire(fn(call) { call() }, fire_armed)
  jni_set_drive(fn(call) { call() }, drive_body)
}

///|
extern "C" fn jni_java_gc() -> Unit = "jni_java_gc"

///|
extern "C" fn jni_sleep_ms(ms : Int) -> Unit = "jni_sleep_ms"

///|
extern "C" fn jni_is_main_looper() -> Int = "jni_is_main_looper"

///|
extern "C" fn jni_pump(timeout_ms : Int) -> Unit = "jni_pump"

///|
extern "C" fn jni_set_fire(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_set_fire"

///|
extern "C" fn jni_set_drive(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_set_drive"

///|
#borrow(box)
extern "C" fn jni_drive_wait(box : @JniRuntime.CallBox) -> Int = "jni_drive_wait"

///|
extern "C" fn jni_wait_finished() -> Int = "jni_wait_finished"

///|
extern "C" fn jni_wait_mark_done() -> Unit = "jni_wait_mark_done"

///|
extern "C" fn jni_mark_waiting() -> Unit = "jni_mark_waiting"

///|
extern "C" fn jni_ui_flag_set() -> Unit = "jni_ui_flag_set"

///|
#borrow(box, task)
extern "C" fn jni_probe_ui_while_waiting(
  box : @JniRuntime.CallBox,
  task : @JniRuntime.JObject,
) -> Int = "jni_probe_ui_while_waiting"