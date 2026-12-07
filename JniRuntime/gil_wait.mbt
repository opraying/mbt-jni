///|
/// Clears the recorded GIL wait samples.
pub fn gil_wait_reset() -> Unit {
  jni_gil_wait_reset()
}

///|
/// Starts (`true`) or stops recording how long each GIL acquire waits.
pub fn gil_wait_arm(on : Bool) -> Unit {
  jni_gil_wait_arm(if on { 1 } else { 0 })
}

///|
/// Number of recorded GIL wait samples.
pub fn gil_wait_count() -> Int32 {
  jni_gil_wait_count()
}

///|
/// The `pct` percentile GIL wait in nanoseconds, or `-1` with no samples.
pub fn gil_wait_pct(pct : Int32) -> Int64 {
  jni_gil_wait_pct(pct)
}

///|
extern "C" fn jni_gil_wait_reset() -> Unit = "jni_gil_wait_reset"

///|
extern "C" fn jni_gil_wait_arm(on : Int32) -> Unit = "jni_gil_wait_arm"

///|
extern "C" fn jni_gil_wait_count() -> Int32 = "jni_gil_wait_count"

///|
extern "C" fn jni_gil_wait_pct(pct : Int32) -> Int64 = "jni_gil_wait_pct"

///|
/// Releases and re-takes the GIL, so a waiting thread can run. For tests.
pub fn gil_ping() -> Unit {
  jni_gil_ping()
}

///|
extern "C" fn jni_gil_ping() -> Unit = "jni_gil_ping"

///|
/// A GIL safepoint that returns `x + 1`. For tests and benchmarks.
pub fn gil_touch(x : Int32) -> Int32 {
  jni_gil_touch(x)
}

///|
extern "C" fn jni_gil_touch(x : Int32) -> Int32 = "jni_gil_touch"

///|
/// Deprecated: releasing the `JniRuntime` GIL while running arbitrary MoonBit
/// closures is unsound because Perceus RC is single-threaded. Blocking C/JNI
/// calls must release and restore the GIL inside C FFI stubs instead.
/// This wrapper now executes `f` with the GIL held to preserve safety and API
/// compatibility.
#deprecated("Releasing the GIL around MoonBit closures is unsound; release the GIL inside C FFI stubs instead.")
pub fn[R] with_gil_released(f : () -> R raise?) -> R raise? {
  f()
}

///|
extern "C" fn jni_is_realtime_thread() -> Int32 = "jni_is_realtime_thread"

///|
/// Returns `true` when the current thread runs under a real-time scheduling
/// policy (`SCHED_FIFO` or `SCHED_RR`, such as an Android AAudio real-time
/// audio callback thread). Never enter the MoonBit runtime or acquire the GIL
/// on a real-time thread; set `JNI_ABORT_ON_RT_GIL=1` during testing to abort
/// loudly if a real-time thread attempts to acquire the GIL. Always returns
/// `false` on non-Android host targets.
pub fn is_realtime_thread() -> Bool {
  jni_is_realtime_thread() != 0
}
