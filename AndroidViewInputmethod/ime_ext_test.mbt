///|
test "Canvas IME helpers behave safely on non-Android hosts" {
  if @JniRuntime.is_android() {
    return
  }
  let view = @AndroidView.View::from_jobject(@JniRuntime.null_object())
  assert_false(@AndroidViewInputmethod.show_soft_keyboard(view))
  assert_false(@AndroidViewInputmethod.hide_soft_keyboard(view))

  let mut unavail = false
  ignore(
    @AndroidViewInputmethod.new_canvas_input_connection(
      view,
      on_commit=fn(_s) { () },
      on_composing=fn(_s, _pos) { () },
      on_finish_composing=fn() { () },
      on_delete_surrounding=fn(_b, _a) { () },
    ),
  ) catch {
    @JniRuntime.JniError::Exception(_) as e => unavail = e.is_unavailable()
    _ => ()
  }
  assert_true(unavail)
}
