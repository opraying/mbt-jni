///|
test "IsView and IsViewGroup typed helpers accept subclasses safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let nil = @JniRuntime.null_object()
  let vg = @AndroidView.ViewGroup::from_jobject(nil)
  let surface = @AndroidView.SurfaceView::from_jobject(nil)
  let texture = @AndroidView.TextureView::from_jobject(nil)
  let stub = @AndroidView.ViewStub::from_jobject(nil)
  let params = @AndroidView.ViewGroup_MarginLayoutParams::from_jobject(nil)

  vg.add_view_typed(surface)
  vg.add_view_layout_typed(texture, params)
  vg.remove_view_typed(surface)

  @AndroidView.add_view_typed(vg, stub)
  @AndroidView.add_view_layout_typed(vg, texture, params)

  let click_sub = @AndroidView.on_click_typed(surface, fn(_v) { () })
  assert_true(!click_sub.is_active())
  click_sub.cancel()

  let pad_sub = @AndroidView.apply_system_bar_padding_typed(texture)
  assert_true(!pad_sub.is_active())
  pad_sub.cancel()
}
