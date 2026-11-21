///|
test "instance and static fields round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let ctor = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe",
    b"<init>",
    b"()V",
    false,
  )
  let slot = @JniRuntime.FieldCell::make(
    b"research/mbt/testharness/Probe",
    b"slot",
    b"I",
    false,
  )
  let shared = @JniRuntime.FieldCell::make(
    b"research/mbt/testharness/Probe",
    b"shared",
    b"I",
    true,
  )
  let konst = @JniRuntime.FieldCell::make(
    b"research/mbt/testharness/Probe",
    b"CONST",
    b"I",
    true,
  )
  match ctor.invoke_new(@JniRuntime.Args::make(0)) {
    None => assert_true(false)
    Some(obj) => {
      assert_true(slot.get_i32(obj) == 4)
      slot.set_i32(obj, 9)
      assert_true(slot.get_i32(obj) == 9)
      assert_true(shared.get_static_i32() == 3)
      shared.set_static_i32(8)
      assert_true(shared.get_static_i32() == 8)
      // The generated constant for this field is 7. The runtime read matches it.
      assert_true(konst.get_static_i32() == 7)
      let _hold = obj
      ignore(_hold)
    }
  }
}
