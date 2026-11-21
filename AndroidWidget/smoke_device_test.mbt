///|
fn widget_context() -> @AndroidContent.Context? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidContent.Context::from_jobject(obj))
  }
}

///|
/// port-status: accepted
test "text view set and get" {
  if !@JniHarness.on_device() {
    return
  }
  match widget_context() {
    None => assert_true(false)
    Some(ctx) => {
      let view = @AndroidWidget.TextView::new(ctx)
      view.set_text("hi")
      match view.get_text() {
        None => assert_true(false)
        Some(text) => assert_eq(text.to_string_(), "hi")
      }
    }
  }
}
