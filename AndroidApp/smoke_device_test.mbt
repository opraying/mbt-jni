///|
fn app_activity() -> @AndroidApp.Activity? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidApp.Activity::from_jobject(obj))
  }
}

///|
/// port-status: accepted
test "activity title round trip" {
  if !@JniHarness.on_device() {
    return
  }
  match app_activity() {
    None => assert_true(false)
    Some(activity) => {
      activity.set_title("mbt")
      match activity.get_title() {
        None => assert_true(false)
        Some(title) => assert_eq(title.to_string_(), "mbt")
      }
    }
  }
}
