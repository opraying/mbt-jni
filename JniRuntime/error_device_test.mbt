///|
test "member_available does not abort" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(
    @JniRuntime.member_available(b"java/lang/String", b"length", b"()I", false),
  )
  assert_true(
    !@JniRuntime.member_available(
      b"java/lang/String",
      b"noSuchMethod",
      b"()V",
      false,
    ),
  )
}

///|
test "checked exception raises and the next call works" {
  if !@JniHarness.on_device() {
    return
  }
  try {
    let fail = @JniRuntime.lookup_member(
      b"research/mbt/testharness/Probe",
      b"checkedFail",
      b"()V",
      true,
    )
    fail.invoke_static_void(@JniRuntime.Args::make(0))
    @JniRuntime.check_jni()
    assert_true(false)
  } catch {
    _ => ()
  }
  let hit = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"hit",
    b"()I",
    true,
  )
  assert_eq(hit.invoke_static_i32(@JniRuntime.Args::make(0)), 1)
}
