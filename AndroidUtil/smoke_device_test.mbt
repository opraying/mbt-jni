///|
/// port-status: accepted
test "display metrics stores a width" {
  if !@JniHarness.on_device() {
    return
  }
  let metrics = @AndroidUtil.DisplayMetrics::new()
  metrics.set_width_pixels(1080)
  assert_eq(metrics.get_width_pixels(), 1080)
}
