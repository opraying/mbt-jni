///|
/// port-status: accepted
test "string builder append round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let builder = @JavaLang.StringBuilder::new()
  ignore(builder.append_int(7))
  assert_eq(builder.to_string_(), "7")
}
