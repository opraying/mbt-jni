///|
test "new_string length" {
  if !@JniHarness.on_device() {
    return
  }
  let n = match @JniRuntime.new_string(b"moon") {
    None => -1
    Some(text) => {
      let length_of = @JniRuntime.lookup_member(
        b"java/lang/String",
        b"length",
        b"()I",
        false,
      )
      let args = @JniRuntime.Args::make(0)
      length_of.invoke_i32(text, args)
    }
  }
  assert_eq(n, 4)
}
