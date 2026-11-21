///|
test "unchecked exception is not stolen by check_jni" {
  if !@JniHarness.on_device() {
    return
  }
  let expect = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"expectRethrow",
    b"(Ljava/lang/String;)V",
    true,
  )
  match @JniRuntime.new_string(b"java.lang.IllegalStateException") {
    None => assert_true(false)
    Some(name) => {
      let args = @JniRuntime.Args::make(1)
      args.set_obj(0, name)
      expect.invoke_static_void(args)
      let _keep = name
      let _ = _keep
    }
  }
  let boom = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"uncheckedFail",
    b"()V",
    true,
  )
  boom.invoke_static_void(@JniRuntime.Args::make(0))
  try {
    let checked = @JniRuntime.lookup_member(
      b"research/mbt/testharness/Probe",
      b"checkedFail",
      b"()V",
      true,
    )
    checked.invoke_static_void(@JniRuntime.Args::make(0))
    @JniRuntime.check_jni()
  } catch {
    _ => assert_true(false)
  }
}
