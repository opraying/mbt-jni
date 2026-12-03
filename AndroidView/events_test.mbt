///|
test "View::perform_haptic_tap is safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let view = @AndroidView.View::from_jobject(@JniRuntime.null_object())
  assert_true(!view.perform_haptic_tap())
}

///|
test "generic motion, rotary scroll, and batch_read are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let view = @AndroidView.View::from_jobject(@JniRuntime.null_object())
  let sub = view.on_generic_motion(fn(_v, _ev) { true })
  assert_true(!sub.is_active())
  sub.cancel()
  let ev = @AndroidView.MotionEvent::from_jobject(@JniRuntime.null_object())
  assert_true(ev.batch_read() is None)
  assert_true(ev.rotary_scroll() is None)
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  assert_eq(@AndroidView.scaled_vertical_scroll_factor(ctx), (64.0 : Float))
}
