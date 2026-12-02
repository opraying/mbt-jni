///|
fn main {
  let dir = jni_host_dir()
  let lib_name = jni_lib_name()
  jni_write_bytes(
    dir + "/MbtActivity.class",
    @JniTools.mbt_activity_class(lib_name),
  )
  jni_write_bytes(
    dir + "/MbtApplication.class",
    @JniTools.mbt_application_class(lib_name),
  )
  jni_write_bytes(dir + "/MbtAdapter.class", @JniTools.mbt_adapter_class())
  jni_write_bytes(dir + "/MbtBench.class", @JniTools.mbt_bench_class())
  let stub_lib = if jni_stub_load_lib() == "1" { lib_name } else { "" }
  // Subclass stubs: JNI_STUBS lists generated/stubs/*.stub (pack-apk.sh).
  for path in jni_stub_list().split(" ") {
    let file = path.to_owned()
    if file == "" {
      continue
    }
    match @JniTools.StubSpec::parse(jni_read_text(file)) {
      None => println("JniHostGen: skip " + file)
      Some(spec) =>
        jni_write_bytes(
          dir + "/stubs/" + @JniTools.dotted(spec.name) + ".class",
          @JniTools.stub_class_with_lib(spec, stub_lib),
        )
    }
  }
}

///|
extern "C" fn jni_stub_load_lib() -> String = "jni_stub_load_lib"

///|
extern "C" fn jni_host_dir() -> String = "jni_host_dir"

///|
extern "C" fn jni_lib_name() -> String = "jni_lib_name"

///|
extern "C" fn jni_stub_list() -> String = "jni_stub_list"

///|
#borrow(path)
extern "C" fn jni_read_text(path : String) -> String = "jni_read_text"

///|
#borrow(path, bytes)
extern "C" fn jni_write_bytes(path : String, bytes : Bytes) -> Unit = "jni_write_bytes"
