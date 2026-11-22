///|
/// 3.2 Fetch / HTTP GET (bytes) via run_blocking
pub async fn habit_fetch(url : String) -> Bytes raise @JniRuntime.JniError {
  @JniRuntime.run_blocking(() => {
    @JavaNet.URL::new(url)
    .open_connection()
    .input_stream()
    .read_all_bytes()
    .to_bytes()
  })
}

///|
/// 3.3 Run async with a timeout
pub fn habit_run_with_timeout(url : String) -> Unit {
  @JniRuntime.run_async(async fn() {
    match @JniRuntime.with_timeout_ms(5000, async fn() { habit_fetch(url) }) {
      Some(bytes) => println("got \{bytes.length()} bytes")
      None => println("timed out")
    }
  })
}

///|
/// 3.5 Read a file
pub fn habit_read_file(path : String) -> Bytes raise @JniRuntime.JniError {
  @JavaNioFile.Files::read_all_bytes(
    @JavaNioFile.Path::from_string(path),
  ).to_bytes()
}

///|
/// 3.6 Implement / subclass a platform type (single-method SAM)
pub fn habit_click_listener(
  count : @ref.Ref[Int],
) -> @AndroidView.View_OnClickListener raise @JniRuntime.JniError {
  @AndroidView.View_OnClickListener::implement(fn(_v) {
    count.val = count.val + 1
  })
}

///|
/// 3.1 + 3.4 Window/view creation and button click habit
fn build(activity : @AndroidApp.Activity) -> Unit {
  let count : @ref.Ref[Int] = @ref.Ref(0)
  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)
  let label = @AndroidWidget.TextView::new(activity)
  label.set_text("Hello from MoonBit")
  let button = @AndroidWidget.Button::new(activity)
  button.set_text("Increment")
  let _sub = button.on_click(fn(_v) {
    count.val = count.val + 1
    label.set_text("Count: \{count.val}")
  })
  let params = @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  layout.add_view_layout_params(label, params)
  layout.add_view_layout_params(button, params)
  activity.set_content_view(layout)
}

///|
fn init {
  @AndroidApp.run_app(on_create=build)
}
