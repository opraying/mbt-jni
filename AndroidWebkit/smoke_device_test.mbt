///|
/// port-status: smoke
test "cookie manager accepts cookies" {
  if !@JniHarness.on_device() {
    return
  }
  match @AndroidWebkit.CookieManager::get_instance() {
    None => assert_true(false)
    Some(manager) => {
      manager.set_accept_cookie(true)
      manager.set_cookie("https://example.com", "a=b")
      match manager.get_cookie("https://example.com") {
        None => assert_true(false)
        Some(cookie) => assert_true(cookie.length() > 0)
      }
    }
  }
}
