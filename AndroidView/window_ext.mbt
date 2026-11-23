///|
fn system_bars_appearance_flags(
  light_status_bar : Bool,
  light_nav_bar : Bool,
) -> (Int, Int) {
  let mask = WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS |
    WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS
  let mut appearance = 0
  if light_status_bar {
    appearance = appearance | WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS
  }
  if light_nav_bar {
    appearance = appearance |
      WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS
  }
  (appearance, mask)
}

///|
/// Configure edge-to-edge rendering on `window` (`WindowCompat`-equivalent on
/// API 33+): disables decor fitting for system windows, sets transparent status
/// and navigation bar colors without forced contrast scrims, and updates the
/// `WindowInsetsController` light/dark bar icon appearance.
///
/// Safe no-op on non-Android hosts without a JVM.
pub fn configure_edge_to_edge(
  window : Window,
  light_status_bar? : Bool = false,
  light_nav_bar? : Bool = false,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  window.set_decor_fits_system_windows(false)
  window.set_status_bar_color(0)
  window.set_navigation_bar_color(0)
  window.set_status_bar_contrast_enforced(false)
  window.set_navigation_bar_contrast_enforced(false)
  match window.insets_controller() {
    Some(controller) => {
      let (appearance, mask) = system_bars_appearance_flags(
        light_status_bar, light_nav_bar,
      )
      controller.set_system_bars_appearance(appearance, mask)
    }
    None => ()
  }
  @JniRuntime.check_jni() catch {
    _ => ()
  }
}

///|
/// Method alias for `configure_edge_to_edge(self, light_status_bar~, light_nav_bar~)`.
pub fn Window::configure_edge_to_edge(
  self : Window,
  light_status_bar? : Bool = false,
  light_nav_bar? : Bool = false,
) -> Unit {
  configure_edge_to_edge(self, light_status_bar~, light_nav_bar~)
}

///|
/// Registers a `View.OnApplyWindowInsetsListener` on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener.
/// Returns `Subscription::empty()` safely on non-Android hosts.
pub fn View::on_window_insets(
  self : View,
  handler : (View, WindowInsets) -> WindowInsets,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnApplyWindowInsetsListener::implement(fn(v, insets) {
      handler(v, insets)
    })
    self.set_on_apply_window_insets_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_apply_window_insets_listener(
            View_OnApplyWindowInsetsListener::from_jobject(
              @JniRuntime.null_object(),
            ),
          )
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}

///|
/// Applies system bar (and optionally display cutout / IME) insets to `self`'s
/// padding while preserving `self`'s initial padding, returning a `Subscription`
/// whose `cancel()` detaches the listener.
/// Returns `Subscription::empty()` safely on non-Android hosts.
pub fn View::apply_system_bar_padding(
  self : View,
  include_display_cutout? : Bool = true,
  include_ime? : Bool = false,
  left? : Bool = true,
  top? : Bool = true,
  right? : Bool = true,
  bottom? : Bool = true,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let base_l = self.padding_left()
  let base_t = self.padding_top()
  let base_r = self.padding_right()
  let base_b = self.padding_bottom()
  let mut mask = WindowInsets_Type::system_bars()
  if include_display_cutout {
    mask = mask | WindowInsets_Type::display_cutout()
  }
  if include_ime {
    mask = mask | WindowInsets_Type::ime()
  }
  let sub = self.on_window_insets(fn(v, window_insets) {
    let insets = window_insets.get_insets(mask)
    v.set_padding(
      base_l + (if left { insets.get_left() } else { 0 }),
      base_t + (if top { insets.get_top() } else { 0 }),
      base_r + (if right { insets.get_right() } else { 0 }),
      base_b + (if bottom { insets.get_bottom() } else { 0 }),
    )
    window_insets
  })
  self.request_apply_insets()
  sub
}
