///|
/// port-status: accepted
test "bundle put and get string" {
  if !@JniHarness.on_device() {
    return
  }
  let bundle = @AndroidOs.Bundle::new()
  bundle.as_base_bundle().put_string(Some("k"), Some("v"))
  assert_eq(bundle.as_base_bundle().get_string(Some("k")), Some("v"))
}
