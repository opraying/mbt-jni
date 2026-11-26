///|
extern "C" fn jni_call_count() -> Int32 = "jni_call_count"

///|
extern "C" fn jni_call_reset() -> Unit = "jni_call_reset"

///|
/// `-1` when this binary is a release build: the counter is compiled out.
pub fn call_count() -> Int32 {
  jni_call_count()
}

///|
/// Zeroes the JNI call counter read by `call_count`.
pub fn call_reset() -> Unit {
  jni_call_reset()
}
