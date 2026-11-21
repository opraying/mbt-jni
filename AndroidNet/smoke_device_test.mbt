///|
/// port-status: smoke
test "uri parse keeps the string" {
  if !@JniHarness.on_device() {
    return
  }
  match @AndroidNet.Uri::parse("https://example.com") {
    None => assert_true(false)
    Some(uri) => assert_eq(uri.to_string_(), Some("https://example.com"))
  }
}
