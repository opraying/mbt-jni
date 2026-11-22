///|
/// port-status: accepted
test "view ids are positive" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(@AndroidView.View::generate_view_id() > 0)
}

///|
/// port-status: smoke
test "perform_haptic_tap does not throw on a fresh View" {
  if !@JniHarness.on_device() {
    return
  }
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => assert_true(false)
    Some(obj) => {
      let view = @AndroidView.View::new(@AndroidContent.Context::from_jobject(obj))
      ignore(view.perform_haptic_tap())
    }
  }
}
