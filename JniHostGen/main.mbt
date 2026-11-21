///|
fn main {
  let dir = jni_host_dir()
  jni_write_bytes(dir + "/MbtActivity.class", @JniTools.mbt_activity_class(jni_lib_name()))
  jni_write_bytes(dir + "/MbtAdapter.class", @JniTools.mbt_adapter_class())
  jni_write_bytes(dir + "/MbtBench.class", @JniTools.mbt_bench_class())
}

///|
extern "C" fn jni_host_dir() -> String = "jni_host_dir"

///|
extern "C" fn jni_lib_name() -> String = "jni_lib_name"

///|
#borrow(path, bytes)
extern "C" fn jni_write_bytes(path : String, bytes : Bytes) -> Unit = "jni_write_bytes"
