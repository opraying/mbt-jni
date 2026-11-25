///|
test "Activity::configure_edge_to_edge is safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let activity = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  activity.configure_edge_to_edge(light_status_bar=true, light_nav_bar=true)
}

///|
test "Activity::set_content_view_typed accepts IsView subclasses safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let nil = @JniRuntime.null_object()
  let activity = @AndroidApp.Activity::from_jobject(nil)
  let group = @AndroidApp.ActivityGroup::from_jobject(nil)
  let texture = @AndroidView.TextureView::from_jobject(nil)
  activity.set_content_view_typed(texture)
  @AndroidApp.set_content_view_typed(group, texture)
}
