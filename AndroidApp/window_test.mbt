///|
test "Activity::configure_edge_to_edge is safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let activity = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  activity.configure_edge_to_edge(light_status_bar=true, light_nav_bar=true)
}
