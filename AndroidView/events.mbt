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
