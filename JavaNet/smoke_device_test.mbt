///|
/// port-status: smoke
test "URI and URL basic constructors" {
  if !@JniHarness.on_device() {
    return
  }
  let uri = @JavaNet.URI::new("https://example.com/hello?a=1")
  assert_eq(uri.host(), Some("example.com"))
  let url = @JavaNet.URL::new("https://example.com/hello?a=1")
  assert_eq(url.protocol(), Some("https"))
  assert_eq(url.host(), Some("example.com"))
}
