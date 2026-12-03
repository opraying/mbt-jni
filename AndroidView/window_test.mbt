///|
test "window chrome helpers are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let win = @AndroidView.Window::from_jobject(@JniRuntime.null_object())
  @AndroidView.configure_edge_to_edge(
    win,
    light_status_bar=true,
    light_nav_bar=true,
  )
  win.configure_edge_to_edge()

  let view = @AndroidView.View::from_jobject(@JniRuntime.null_object())
  let insets_sub = view.on_window_insets(fn(_v, wi) { wi })
  assert_true(!insets_sub.is_active())
  insets_sub.cancel()

  let pad_sub = view.apply_system_bar_padding()
  assert_true(!pad_sub.is_active())
  pad_sub.cancel()

  let ime_sub = view.on_ime_animation(fn(_bottom, _fraction) { () })
  assert_true(!ime_sub.is_active())
  ime_sub.cancel()
}

///|
test "View::new_batch_draw_host compiles and raises unavailable cleanly on host" {
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  let mut unavail = false
  ignore(
    @AndroidView.View::new_batch_draw_host(ctx, on_draw=fn(_v, batch, _w, _h) {
      batch.fill_rect(0.0, 0.0, 10.0, 10.0, 0xFFFFFFFF)
    }),
  ) catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
