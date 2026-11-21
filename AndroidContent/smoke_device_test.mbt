///|
/// port-status: accepted
test "intent stores an action" {
  if !@JniHarness.on_device() {
    return
  }
  let intent = @AndroidContent.Intent::new_string("android.intent.action.VIEW")
  assert_eq(intent.get_action(), Some("android.intent.action.VIEW"))
}
