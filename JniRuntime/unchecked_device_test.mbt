///|
test "unchecked exception reaches java" {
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
  let hit = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"hit",
    b"()I",
    true,
  )
  assert_eq(hit.invoke_static_i32(@JniRuntime.Args::make(0)), 0)
}
