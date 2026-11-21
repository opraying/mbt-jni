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
///|
/// port-status: smoke
test "boolean getters and pinned overloads on widgets" {
  if !@JniHarness.on_device() {
    return
  }
  match widget_context() {
    None => assert_true(false)
    Some(ctx) => {
      let view = @AndroidWidget.TextView::new(ctx)
      assert_true(view.is_enabled())
      view.set_enabled(false)
      assert_true(!view.is_enabled())
      view.set_text_color(0xFF112233)
      assert_eq(view.get_current_text_color(), 0xFF112233)
      let button = @AndroidWidget.Button::new(ctx)
      button.set_text_color(0xFF445566)
      assert_eq(button.get_current_text_color(), 0xFF445566)
      view.set_text("hello")
      match view.get_text() {
        None => assert_true(false)
        Some(text) => {
          assert_true(text.length() == 5)
          assert_eq(text.char_at(1), (0x65 : UInt16))
        }
      }
    }
  }
}
