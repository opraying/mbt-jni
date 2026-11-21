///|
/// port-status: smoke
test "settings object prints" {
  if !@JniHarness.on_device() {
    return
  }
  let settings = @AndroidProvider.Settings::new()
  assert_true(settings.to_string().length() > 0)
}
