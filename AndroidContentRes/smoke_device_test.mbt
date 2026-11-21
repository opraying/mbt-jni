///|
/// port-status: smoke
test "configuration round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let config = @AndroidContentRes.Configuration::new()
  config.set_orientation(1)
  assert_eq(config.get_orientation(), 1)
}
