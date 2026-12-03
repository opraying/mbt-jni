///|
/// - **Overlay**: raii-async

///|
/// Registers a click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener (`set_on_click_listener(None)`).
pub fn View::on_click(
  self : View,
  handler : (View) -> Unit,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnClickListener::implement(fn(v) {
      match v {
        Some(view) => handler(view)
        None => ()
      }
    })
    self.set_on_click_listener(Some(listener))
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) => view.set_on_click_listener((None : View_OnClickListener?))
        None => ()
      }
    })
  } catch {
    _ => {
      let sub = @JniRuntime.Subscription::new(fn() { () })
      sub.cancel()
      sub
    }
  }
}

///|
/// Registers a long-click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener (`set_on_long_click_listener(None)`).
pub fn View::on_long_click(
  self : View,
  handler : (View) -> Bool,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnLongClickListener::implement(fn(v) {
      match v {
        Some(view) => handler(view)
        None => false
      }
    })
    self.set_on_long_click_listener(Some(listener))
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_long_click_listener((None : View_OnLongClickListener?))
        None => ()
      }
    })
  } catch {
    _ => {
      let sub = @JniRuntime.Subscription::new(fn() { () })
      sub.cancel()
      sub
    }
  }
}

///|
/// Registers a touch handler on `self` and returns a `Subscription` whose
/// `cancel()` clears the listener (`set_on_touch_listener(null)`).
pub fn View::on_touch(
  self : View,
  handler : (View, MotionEvent) -> Bool,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnTouchListener::implement(fn(v, ev) {
      match (v, ev) {
        (Some(view), Some(event)) => handler(view, event)
        _ => false
      }
    })
    self.set_on_touch_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_touch_listener(
            View_OnTouchListener::from_jobject(@JniRuntime.null_object()),
          )
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}

///|
/// Registers a hardware key handler on `self` and returns a `Subscription` whose
/// `cancel()` clears the listener (`set_on_key_listener(null)`).
pub fn View::on_key(
  self : View,
  handler : (View, Int32, KeyEvent) -> Bool,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnKeyListener::implement(fn(v, key_code, ev) {
      match (v, ev) {
        (Some(view), Some(event)) => handler(view, key_code, event)
        _ => false
      }
    })
    self.set_on_key_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_key_listener(
            View_OnKeyListener::from_jobject(@JniRuntime.null_object()),
          )
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}

///|
/// Registers a focus-change handler on `self` and returns a `Subscription` whose
/// `cancel()` clears the listener (`set_on_focus_change_listener(null)`).
pub fn View::on_focus_change(
  self : View,
  handler : (View, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnFocusChangeListener::implement(fn(v, has_focus) {
      match v {
        Some(view) => handler(view, has_focus)
        None => ()
      }
    })
    self.set_on_focus_change_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_focus_change_listener(
            View_OnFocusChangeListener::from_jobject(@JniRuntime.null_object()),
          )
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}

///|
/// Triggers a standard keyboard-tap haptic pulse on `self`
/// (`performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)`).
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn View::perform_haptic_tap(self : View) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  self.perform_haptic_feedback(HapticFeedbackConstants_KEYBOARD_TAP)
}

///|
/// Registers a generic motion handler (`View.OnGenericMotionListener`) on
/// `self` — including mouse scroll wheels, joysticks, and Wear OS Digital
/// Crown rotary encoders — and returns a `Subscription` whose `cancel()`
/// clears the listener.
/// Returns `Subscription::empty()` safely on non-Android hosts.
pub fn View::on_generic_motion(
  self : View,
  handler : (View, MotionEvent) -> Bool,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = View_OnGenericMotionListener::implement(fn(v, ev) {
      match (v, ev) {
        (Some(view), Some(event)) => handler(view, event)
        _ => false
      }
    })
    self.set_on_generic_motion_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(view) =>
          view.set_on_generic_motion_listener(
            View_OnGenericMotionListener::from_jobject(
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
/// Reads action, pointer coordinates, rotary/scroll axes, and (optionally)
/// historical samples from `self` in a single native JNI round-trip.
/// Returns `None` safely on non-Android hosts without a JVM.
pub fn MotionEvent::batch_read(
  self : MotionEvent,
  include_history~ : Bool = true,
) -> @JniRuntime.MotionEventBatch? {
  if !@JniRuntime.is_android() {
    return None
  }
  Some(@JniRuntime.motion_event_batch(self.as_jobject(), include_history~)) catch {
    _ => None
  }
}

///|
/// Extracts the Wear OS Digital Crown / rotary encoder scroll delta
/// (`MotionEvent.AXIS_SCROLL`) when `self` originated from
/// `InputDevice.SOURCE_ROTARY_ENCODER`. Multiply by
/// `scaled_vertical_scroll_factor(ctx)` to convert to scroll pixels.
/// Returns `None` on non-Android hosts or non-rotary events.
pub fn MotionEvent::rotary_scroll(self : MotionEvent) -> Float? {
  if !@JniRuntime.is_android() {
    return None
  }
  if !self.is_from_source(InputDevice_SOURCE_ROTARY_ENCODER) {
    return None
  }
  Some(self.get_axis_value(@JniRuntime.MOTION_AXIS_SCROLL))
}

///|
/// Returns the platform's vertical scroll pixel factor
/// (`ViewConfiguration.get(ctx).getScaledVerticalScrollFactor()`), useful for
/// converting rotary crown or mouse wheel deltas into pixel scroll distances.
/// Returns `64.0` safely on non-Android hosts.
pub fn[C : @AndroidContent.IsContext] scaled_vertical_scroll_factor(
  ctx : C,
) -> Float {
  if !@JniRuntime.is_android() {
    return 64.0
  }
  match ViewConfiguration::get(ctx) {
    Some(vc) => vc.scaled_vertical_scroll_factor()
    None => 64.0
  }
}
