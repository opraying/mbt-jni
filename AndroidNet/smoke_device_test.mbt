///|
/// port-status: smoke
test "uri parse keeps the string" {
  if !@JniHarness.on_device() {
    return
  }
  // `Uri.parse` is pinned non-null in translation-config.toml.
  let uri = @AndroidNet.Uri::parse("https://example.com")
  assert_eq(uri.to_string_(), Some("https://example.com"))
  assert_eq(uri.get_host(), Some("example.com"))
}