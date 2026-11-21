///|
test "nested entry keeps the outer gil" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(@JniHarness.nested_gil_keeps_outer())
}

///|
test "java thread reenters moonbit" {
  if !@JniHarness.on_device() {
    return
  }
  let cross = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"crossThread",
    b"()I",
    true,
  )
  assert_eq(cross.invoke_static_i32(@JniRuntime.Args::make(0)), 7)
}
