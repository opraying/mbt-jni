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
pub fn gil_wait_count() -> Int {
  jni_gil_wait_count()
}

///|
/// The `pct` percentile GIL wait in nanoseconds, or `-1` with no samples.
pub fn gil_wait_pct(pct : Int) -> Int64 {
  jni_gil_wait_pct(pct)
}

///|
extern "C" fn jni_gil_wait_reset() -> Unit = "jni_gil_wait_reset"

///|
extern "C" fn jni_gil_wait_arm(on : Int) -> Unit = "jni_gil_wait_arm"

///|
extern "C" fn jni_gil_wait_count() -> Int = "jni_gil_wait_count"

///|
extern "C" fn jni_gil_wait_pct(pct : Int) -> Int64 = "jni_gil_wait_pct"

///|
/// Releases and re-takes the GIL, so a waiting thread can run. For tests.
pub fn gil_ping() -> Unit {
  jni_gil_ping()
}

///|
extern "C" fn jni_gil_ping() -> Unit = "jni_gil_ping"

///|
/// A GIL safepoint that returns `x + 1`. For tests and benchmarks.
pub fn gil_touch(x : Int) -> Int {
  jni_gil_touch(x)
}

///|
extern "C" fn jni_gil_touch(x : Int) -> Int = "jni_gil_touch"
