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
      match view.text() {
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
      assert_eq(view.current_text_color(), 0xFF112233)
      let button = @AndroidWidget.Button::new(ctx)
      button.set_text_color(0xFF445566)
      assert_eq(button.current_text_color(), 0xFF445566)
      view.set_text("hello")
      match view.text() {
        None => assert_true(false)
        Some(text) => {
          assert_true(text.length() == 5)
          assert_eq(text.char_at(1), (0x65 : UInt16))
        }
      }
    }
  }
}

///|
/// port-status: smoke
test "PopupMenu add_item and listener helpers" {
  if !@JniHarness.on_device() {
    return
  }
  match widget_context() {
    None => assert_true(false)
    Some(ctx) => {
      let anchor = @AndroidView.View::new(ctx)
      let pm = @AndroidWidget.PopupMenu::new(ctx, anchor)
      match pm.add_item("First", id=101, order=1) {
        None => assert_true(false)
        Some(item) => assert_eq(item.item_id(), 101)
      }
      let click_sub = pm.on_item_click(fn(item) { item.item_id() == 101 })
      assert_true(click_sub.is_active())
      click_sub.cancel()
      assert_true(!click_sub.is_active())
      let dismiss_sub = pm.on_dismiss(fn(_menu) { () })
      assert_true(dismiss_sub.is_active())
      dismiss_sub.cancel()
      assert_true(!dismiss_sub.is_active())
    }
  }
}

///|
/// port-status: smoke
test "EditText on_submit and selection_range" {
  if !@JniHarness.on_device() {
    return
  }
  match widget_context() {
    None => assert_true(false)
    Some(ctx) => {
      let et = @AndroidWidget.EditText::new(ctx)
      let (s0, e0) = et.selection_range()
      assert_true(s0 >= 0 && e0 >= s0)
      et.set_text("hello world")
      et.set_selection_int(2, 7)
      assert_eq(et.selection_range(), (2, 7))
      et.set_selection_range(1, 5)
      assert_eq(et.selection_range(), (1, 5))
      let mut got_action = -1
      let mut got_text = ""
      let sub = et.on_submit(fn(action_id, text) {
        got_action = action_id
        got_text = text
        true
      })
      assert_true(sub.is_active())
      et.on_editor_action(@AndroidViewInputmethod.EditorInfo_IME_ACTION_DONE)
      assert_eq(got_action, @AndroidViewInputmethod.EditorInfo_IME_ACTION_DONE)
      assert_eq(got_text, "hello world")
      sub.cancel()
      assert_true(!sub.is_active())
    }
  }
}
