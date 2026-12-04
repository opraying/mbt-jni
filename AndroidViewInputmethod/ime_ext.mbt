///|
/// - **Overlay**: higher-order

///|
priv struct CanvasInputConnectionCallbacks {
  on_commit : (String) -> Unit
  on_composing : (String, Int32) -> Unit
  on_finish_composing : () -> Unit
  on_delete_surrounding : (Int32, Int32) -> Unit
}

///|
fn char_sequence_to_string(text : @JavaLang.CharSequence?) -> String {
  match text {
    Some(cs) => cs.to_string_()
    None => ""
  }
}

///|
impl BaseInputConnectionImpl for CanvasInputConnectionCallbacks with fn commit_text(
  self,
  _ic,
  text,
  _new_cursor_position,
) {
  (self.on_commit)(char_sequence_to_string(text))
  true
}

///|
impl BaseInputConnectionImpl for CanvasInputConnectionCallbacks with fn set_composing_text(
  self,
  _ic,
  text,
  new_cursor_position,
) {
  (self.on_composing)(char_sequence_to_string(text), new_cursor_position)
  true
}

///|
impl BaseInputConnectionImpl for CanvasInputConnectionCallbacks with fn finish_composing_text(
  self,
  _ic,
) {
  (self.on_finish_composing)()
  true
}

///|
impl BaseInputConnectionImpl for CanvasInputConnectionCallbacks with fn delete_surrounding_text(
  self,
  _ic,
  before_length,
  after_length,
) {
  (self.on_delete_surrounding)(before_length, after_length)
  true
}

///|
fn input_method_manager_for(view : @AndroidView.View) -> InputMethodManager? {
  if !@JniRuntime.is_android() {
    return None
  }
  let ctx = view.context()
  match ctx.get_system_service(@AndroidContent.Context_INPUT_METHOD_SERVICE) {
    Some(service) =>
      Some(InputMethodManager::from_jobject(service.as_jobject()))
    None => None
  }
}

///|
/// Request the Android soft keyboard (IME) to open for `view`.
/// Returns `false` on non-Android hosts or when `InputMethodManager` is unavailable.
pub fn[V : @AndroidView.IsView] show_soft_keyboard(view : V) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  let raw_view = view.as_view()
  match input_method_manager_for(raw_view) {
    Some(imm) => imm.show_soft_input(raw_view, InputMethodManager_SHOW_IMPLICIT)
    None => false
  }
}

///|
/// Hide the Android soft keyboard (IME) attached to `view`'s window token.
/// Returns `false` on non-Android hosts or when `view` has no attached window token.
pub fn[V : @AndroidView.IsView] hide_soft_keyboard(view : V) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  let raw_view = view.as_view()
  match (input_method_manager_for(raw_view), raw_view.window_token()) {
    (Some(imm), Some(token)) => imm.hide_soft_input_from_window(token, 0)
    _ => false
  }
}

///|
/// Construct a `BaseInputConnection` backed by MoonBit closures so a
/// self-rendered Canvas/SurfaceView can receive Android IME composing text,
/// committed strings, and backspace/delete-surrounding events without a native
/// `EditText` widget.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub fn[V : @AndroidView.IsView] new_canvas_input_connection(
  target_view : V,
  on_commit~ : (String) -> Unit,
  on_composing~ : (String, Int32) -> Unit,
  on_finish_composing~ : () -> Unit,
  on_delete_surrounding~ : (Int32, Int32) -> Unit,
) -> BaseInputConnection raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let callbacks : CanvasInputConnectionCallbacks = {
    on_commit,
    on_composing,
    on_finish_composing,
    on_delete_surrounding,
  }
  BaseInputConnection::from_impl(callbacks, target_view.as_view(), true)
}
