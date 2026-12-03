///|
/// - **Overlay**: higher-order

///|
fn system_bars_appearance_flags(
  light_status_bar : Bool,
  light_nav_bar : Bool,
) -> (Int32, Int32) {
  let mask = WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS |
    WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS
  let mut appearance = 0
  if light_status_bar {
    appearance = appearance |
      WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS
  }
  if light_nav_bar {
    appearance = appearance |
      WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS
  }
  (appearance, mask)
}

///|
/// Configure edge-to-edge rendering on `window` (`WindowCompat`-equivalent on
/// API 26+): disables decor fitting for system windows, sets transparent status
/// and navigation bar colors without forced contrast scrims, and updates the
/// light/dark bar icon appearance.
///
/// Safe no-op on non-Android hosts without a JVM.
pub fn configure_edge_to_edge(
  window : Window,
  light_status_bar~ : Bool = false,
  light_nav_bar~ : Bool = false,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  window.set_status_bar_color(0)
  window.set_navigation_bar_color(0)
  if Window::set_status_bar_contrast_enforced_available() {
    window.set_status_bar_contrast_enforced(false) catch {
      _ => ()
    }
  }
  if Window::set_navigation_bar_contrast_enforced_available() {
    window.set_navigation_bar_contrast_enforced(false) catch {
      _ => ()
    }
  }
  if Window::set_decor_fits_system_windows_available() {
    window.set_decor_fits_system_windows(false) catch {
      _ => ()
    }
  } else {
    let decor = window.decor_view()
    let mut flags = decor.system_ui_visibility() |
      View_SYSTEM_UI_FLAG_LAYOUT_STABLE |
      View_SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
      View_SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
    if light_status_bar {
      flags = flags | View_SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
    } else {
      flags = flags & View_SYSTEM_UI_FLAG_LIGHT_STATUS_BAR.lnot()
    }
    if light_nav_bar {
      flags = flags | View_SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
    } else {
      flags = flags & View_SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR.lnot()
    }
    decor.set_system_ui_visibility(flags)
  }
  if Window::insets_controller_available() {
    try {
      match window.insets_controller() {
        Some(controller) =>
          if WindowInsetsController::set_system_bars_appearance_available() {
            let (appearance, mask) = system_bars_appearance_flags(
              light_status_bar, light_nav_bar,
            )
            controller.set_system_bars_appearance(appearance, mask)
          }
        None => ()
      }
    } catch {
      _ => ()
    }
  }
  @JniRuntime.check_jni() catch {
    _ => ()
  }
}

///|
/// Method alias for `configure_edge_to_edge(self, light_status_bar~, light_nav_bar~)`.
pub fn Window::configure_edge_to_edge(
  self : Window,
  light_status_bar~ : Bool = false,
  light_nav_bar~ : Bool = false,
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
  include_display_cutout~ : Bool = true,
  include_ime~ : Bool = false,
  left~ : Bool = true,
  top~ : Bool = true,
  right~ : Bool = true,
  bottom~ : Bool = true,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let base_l = self.padding_left()
  let base_t = self.padding_top()
  let base_r = self.padding_right()
  let base_b = self.padding_bottom()
  let use_insets_api30 = WindowInsets_Type::system_bars_available() &&
    WindowInsets::get_insets_available()
  let mut mask = 0
  if use_insets_api30 {
    try {
      mask = WindowInsets_Type::system_bars()
      if include_display_cutout && WindowInsets_Type::display_cutout_available() {
        mask = mask | WindowInsets_Type::display_cutout()
      }
      if include_ime && WindowInsets_Type::ime_available() {
        mask = mask | WindowInsets_Type::ime()
      }
    } catch {
      _ => ()
    }
  }
  let sub = self.on_window_insets(fn(v, window_insets) {
    let (in_l, in_t, in_r, in_b) = if use_insets_api30 && mask != 0 {
      try {
        let insets = window_insets.get_insets(mask)
        (
          insets.get_left(),
          insets.get_top(),
          insets.get_right(),
          insets.get_bottom(),
        )
      } catch {
        _ =>
          (
            window_insets.system_window_inset_left(),
            window_insets.system_window_inset_top(),
            window_insets.system_window_inset_right(),
            window_insets.system_window_inset_bottom(),
          )
      }
    } else {
      let mut l = window_insets.system_window_inset_left()
      let mut t = window_insets.system_window_inset_top()
      let mut r = window_insets.system_window_inset_right()
      let mut b = window_insets.system_window_inset_bottom()
      if include_display_cutout && WindowInsets::display_cutout_available() {
        try {
          match window_insets.display_cutout() {
            Some(cutout) => {
              if DisplayCutout::safe_inset_left_available() {
                let cl = cutout.safe_inset_left()
                if cl > l {
                  l = cl
                }
              }
              if DisplayCutout::safe_inset_top_available() {
                let ct = cutout.safe_inset_top()
                if ct > t {
                  t = ct
                }
              }
              if DisplayCutout::safe_inset_right_available() {
                let cr = cutout.safe_inset_right()
                if cr > r {
                  r = cr
                }
              }
              if DisplayCutout::safe_inset_bottom_available() {
                let cb = cutout.safe_inset_bottom()
                if cb > b {
                  b = cb
                }
              }
            }
            None => ()
          }
        } catch {
          _ => ()
        }
      }
      (l, t, r, b)
    }
    v.set_padding(
      base_l + (if left { in_l } else { 0 }),
      base_t + (if top { in_t } else { 0 }),
      base_r + (if right { in_r } else { 0 }),
      base_b + (if bottom { in_b } else { 0 }),
    )
    window_insets
  })
  self.request_apply_insets()
  sub
}

///|
priv struct ImeAnimCallback {
  on_progress : (Int32, Float) -> Unit
}

///|
impl WindowInsetsAnimation_CallbackImpl for ImeAnimCallback with fn on_progress(
  self,
  _host,
  insets,
  running_animations,
) {
  let ime_mask = WindowInsets_Type::ime()
  let ime_bottom = insets.get_insets(ime_mask).get_bottom()
  let mut fraction : Float = 0.0
  let count = running_animations.size()
  for i in 0..<count {
    match running_animations.get(i) {
      Some(obj) =>
        match WindowInsetsAnimation::cast(obj) {
          Some(anim) =>
            if (anim.type_mask() & ime_mask) != 0 {
              fraction = anim.interpolated_fraction()
              break
            }
          None => ()
        }
      None => ()
    }
  }
  (self.on_progress)(ime_bottom, fraction)
  insets
}

///|
/// Registers a `WindowInsetsAnimation.Callback` (API 30+) on `self` that
/// invokes `on_progress(ime_bottom_px, interpolated_fraction)` on each frame
/// of a soft-keyboard (IME) transition, returning a `Subscription` whose
/// `cancel()` detaches the callback.
/// Returns `Subscription::empty()` safely on non-Android hosts and API < 30.
pub fn View::on_ime_animation(
  self : View,
  on_progress : (Int32, Float) -> Unit,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() ||
    !WindowInsetsAnimation_Callback::from_impl_available() ||
    !View::set_window_insets_animation_callback_available() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let cb : ImeAnimCallback = { on_progress, }
    let callback = WindowInsetsAnimation_Callback::from_impl(
      cb,
      WindowInsetsAnimation_Callback_DISPATCH_MODE_CONTINUE_ON_SUBTREE,
    )
    self.set_window_insets_animation_callback(Some(callback))
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_window_insets_animation_callback(
            (None : WindowInsetsAnimation_Callback?),
          ) catch {
            _ => ()
          }
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}
