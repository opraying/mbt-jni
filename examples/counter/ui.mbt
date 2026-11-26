///|
let count : @ref.Ref[Int32] = @ref.Ref(0)

///|
let click_sub : @ref.Ref[@JniRuntime.Subscription?] = @ref.Ref(None)

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("counter")
  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)
  let label = @AndroidWidget.TextView::new(activity)
  label.set_text("0")
  let button = @AndroidWidget.Button::new(activity)
  button.set_text("+")
  click_sub.val = Some(
    button.on_click(fn(_v) {
      count.val = count.val + 1
      label.set_text(count.val.to_string())
    }),
  )
  let row_params = @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  layout.add_view_layout_params(label, row_params)
  layout.add_view_layout_params(button, row_params)
  activity.set_content_view(layout)
}

///|
fn destroy(_activity : @AndroidApp.Activity) -> Unit {
  match click_sub.val {
    Some(sub) => sub.cancel()
    None => ()
  }
  click_sub.val = None
}

///|
fn init {
  @AndroidApp.run_app(on_create=build, on_destroy=destroy)
}
