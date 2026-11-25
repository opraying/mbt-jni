///|
/// - **Overlay**: builder-values

///|
/// Configure edge-to-edge window chrome on `self.window()`, forwarding to
/// `@AndroidView.configure_edge_to_edge`.
///
/// Safe no-op on non-Android hosts without a JVM.
pub fn Activity::configure_edge_to_edge(
  self : Activity,
  light_status_bar~ : Bool = false,
  light_nav_bar~ : Bool = false,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  @AndroidView.configure_edge_to_edge(
    self.window(),
    light_status_bar~,
    light_nav_bar~,
  )
}

///|
/// Set the activity content view from any `@AndroidView.IsView` subtype
/// without calling `.as_view()`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[V : @AndroidView.IsView] Activity::set_content_view_typed(
  self : Activity,
  view : V,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  self.set_content_view(view.as_view())
}

///|
/// Set the content view of any `IsActivity` subtype from any
/// `@AndroidView.IsView` subtype without manual upcasts.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[A : IsActivity, V : @AndroidView.IsView] set_content_view_typed(
  activity : A,
  view : V,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  activity.as_activity().set_content_view(view.as_view())
}
