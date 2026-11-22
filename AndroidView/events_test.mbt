///|
test "View::perform_haptic_tap is safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let view = @AndroidView.View::from_jobject(@JniRuntime.null_object())
  assert_true(!view.perform_haptic_tap())
}
