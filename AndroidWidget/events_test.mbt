///|
test "PopupMenu helpers are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let pm = @AndroidWidget.PopupMenu::from_jobject(@JniRuntime.null_object())
  assert_true(pm.add_item("Copy", id=1) is None)
  let click_sub = pm.on_item_click(fn(_item) { true })
  assert_true(!click_sub.is_active())
  click_sub.cancel()
  let dismiss_sub = pm.on_dismiss(fn(_menu) { () })
  assert_true(!dismiss_sub.is_active())
  dismiss_sub.cancel()
}
