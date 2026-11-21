///|
/// port-status: accepted
test "view ids are positive" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(@AndroidView.View::generate_view_id() > 0)
}
