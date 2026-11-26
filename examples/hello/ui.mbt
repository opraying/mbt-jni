///|
let rows : Int32 = 10000

///|
fn row_count() -> Int32 {
  rows
}

///|
fn row_item(index : Int32) -> @JavaLang.Object? {
  @JavaLang.Object::from_string(index.to_string())
}

///|
fn row_id(index : Int32) -> Int64 {
  index.to_int64()
}

///|
fn row_view(
  index : Int32,
  convert : @AndroidView.View?,
  parent : @AndroidView.ViewGroup,
) -> @AndroidView.View? {
  let ctx = parent.context()
  let view = match convert {
    Some(old) =>
      match @AndroidWidget.TextView::cast(old) {
        Some(text) => text
        None => @AndroidWidget.TextView::new(ctx)
      }
    None => @AndroidWidget.TextView::new(ctx)
  }
  view.set_text(index.to_string())
  Some(view.as_view())
}

///|
fn[T : @AndroidView.IsView] add_row(
  layout : @AndroidWidget.LinearLayout,
  child : T,
  width : Int32,
  height : Int32,
) -> Unit {
  let params = @AndroidWidget.LinearLayout_LayoutParams::new(width, height)
  layout.add_view_layout_params(child, params)
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("written in moonbit")
  let title = @AndroidWidget.TextView::new(activity)
  title.set_text("written in moonbit")
  title.set_text_size(28.0)
  title.set_text_color(0xFF000000)
  let list = @AndroidWidget.ListView::new(activity)
  let adapter = @AndroidWidget.base_adapter(
    row_count, row_item, row_id, row_view,
  )
  list.set_adapter(adapter)
  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)
  add_row(layout, title, -1, -2)
  add_row(layout, list, -1, -1)
  activity.set_content_view(layout)
}

///|
fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build))
}
