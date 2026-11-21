///|
fn round_trip(value : String) -> String {
  match @JniRuntime.jstring(value) {
    None => ""
    Some(obj) => obj.as_string()
  }
}

///|
test "utf16 strings round trip" {
  if !@JniHarness.on_device() {
    return
  }
  assert_eq(round_trip(""), "")
  assert_eq(round_trip("\u4e2d\u6587"), "\u4e2d\u6587")
  assert_eq(round_trip("a\u0000b"), "a\u0000b")
  assert_eq(round_trip("\u{1F600}"), "\u{1F600}")
}
