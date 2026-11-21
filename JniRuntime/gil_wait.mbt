///|
pub fn gil_wait_reset() -> Unit {
  jni_gil_wait_reset()
}

///|
pub fn gil_wait_arm(on : Bool) -> Unit {
  jni_gil_wait_arm(if on { 1 } else { 0 })
}

///|
pub fn gil_wait_count() -> Int {
  jni_gil_wait_count()
}

///|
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
pub fn gil_ping() -> Unit {
  jni_gil_ping()
}

///|
extern "C" fn jni_gil_ping() -> Unit = "jni_gil_ping"

///|
pub fn gil_touch(x : Int) -> Int {
  jni_gil_touch(x)
}

///|
extern "C" fn jni_gil_touch(x : Int) -> Int = "jni_gil_touch"
