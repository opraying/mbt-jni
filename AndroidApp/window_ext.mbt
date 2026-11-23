///|
/// Configure edge-to-edge window chrome on `self.window()`, forwarding to
/// `@AndroidView.configure_edge_to_edge`.
///
/// Safe no-op on non-Android hosts without a JVM.
pub fn Activity::configure_edge_to_edge(
  self : Activity,
  light_status_bar? : Bool = false,
  light_nav_bar? : Bool = false,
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
