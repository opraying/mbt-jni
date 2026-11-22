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

///|
test "JniError helpers inspect caught Java exception" {
  if !@JniHarness.on_device() {
    return
  }
  let mut captured : @JniRuntime.JniError = Missing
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
    @JniRuntime.Exception(ex) => captured = @JniRuntime.Exception(ex)
    _ => ()
  }
  assert_true(captured.throwable() is Some(_))
  assert_true(captured.is_instance(b"java/lang/Throwable"))
  assert_true(captured.is_instance(b"java/lang/Exception"))
  assert_true(!captured.is_instance(b"java/lang/Error"))
  assert_true(captured.class_name().contains("Exception"))
  assert_true(captured.message() != "")
  assert_true(captured.stack_trace().contains("checkedFail"))
}

///|
test "CallNonvirtual invokes superclass implementation on Object.toString" {
  if !@JniHarness.on_device() {
    return
  }
  let s = match @JniRuntime.jstring("hello") {
    Some(v) => v
    None => {
      assert_true(false)
      return
    }
  }
  let object_cls = match @JniRuntime.cached_class(b"java/lang/Object") {
    Some(c) => c
    None => {
      assert_true(false)
      return
    }
  }
  let to_str = @JniRuntime.MemberCell::make(
    b"java/lang/Object",
    b"toString",
    b"()Ljava/lang/String;",
    false,
  )
  let virtual_str = to_str.invoke_string(s, @JniRuntime.Args::make(0))
  assert_eq(virtual_str, Some("hello"))
  let nonvirtual_str = to_str.invoke_nonvirtual_string(
    s,
    object_cls,
    @JniRuntime.Args::make(0),
  )
  match nonvirtual_str {
    Some(text) => assert_true(text.has_prefix("java.lang.String@"))
    None => assert_true(false)
  }
}
