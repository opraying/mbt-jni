///|
priv struct TextChangeWatcher {
  weak_view : @JniRuntime.WeakRef[TextView]
  handler : (TextView, String) -> Unit
}

///|
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with before_text_changed(
  _self,
  _tw,
  _s,
  _start,
  _count,
  _after,
) {
  ()
}

///|
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with on_text_changed(
  self,
  _tw,
  s,
  _start,
  _before,
  _count,
) {
  match self.weak_view.get() {
    Some(view) => {
      let text = match s {
        Some(cs) => cs.to_string()
        None => ""
      }
      (self.handler)(view, text)
    }
    None => ()
  }
}

///|
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with after_text_changed(
  _self,
  _tw,
  _s,
) {
  ()
}

///|
/// Registers a click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn TextView::on_click(
  self : TextView,
  handler : (@AndroidView.View) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_view().on_click(handler)
}

///|
/// Registers a long-click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn TextView::on_long_click(
  self : TextView,
  handler : (@AndroidView.View) -> Bool,
) -> @JniRuntime.Subscription {
  self.as_view().on_long_click(handler)
}

///|
/// Registers a text-change handler on `self` via an `AndroidText.TextWatcher`
/// and returns a `Subscription` whose `cancel()` removes the watcher.
pub fn TextView::on_text_changed(
  self : TextView,
  handler : (TextView, String) -> Unit,
) -> @JniRuntime.Subscription {
  let weak_view = @JniRuntime.WeakRef::new(self)
  try {
    let watcher = @AndroidText.TextWatcher::from_impl(
      TextChangeWatcher::{ weak_view, handler },
    )
    let weak_watcher = @JniRuntime.WeakRef::new(watcher)
    self.add_text_changed_listener(watcher)
    @JniRuntime.Subscription::new(fn() {
      match (weak_view.get(), weak_watcher.get()) {
        (Some(view), Some(w)) => view.remove_text_changed_listener(w)
        _ => ()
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
/// Registers a click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn Button::on_click(
  self : Button,
  handler : (@AndroidView.View) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_view().on_click(handler)
}

///|
/// Registers a long-click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn Button::on_long_click(
  self : Button,
  handler : (@AndroidView.View) -> Bool,
) -> @JniRuntime.Subscription {
  self.as_view().on_long_click(handler)
}

///|
/// Registers a click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn EditText::on_click(
  self : EditText,
  handler : (@AndroidView.View) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_view().on_click(handler)
}

///|
/// Registers a long-click handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the listener.
pub fn EditText::on_long_click(
  self : EditText,
  handler : (@AndroidView.View) -> Bool,
) -> @JniRuntime.Subscription {
  self.as_view().on_long_click(handler)
}

///|
/// Registers a text-change handler on `self` and returns a `Subscription` whose
/// `cancel()` removes the watcher.
pub fn EditText::on_text_changed(
  self : EditText,
  handler : (EditText, String) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_text_view().on_text_changed(fn(tv, s) {
    match EditText::cast(tv) {
      Some(et) => handler(et, s)
      None => ()
    }
  })
}

///|
/// Registers a checked-state change handler on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener (`None`).
pub fn CompoundButton::on_checked_change(
  self : CompoundButton,
  handler : (CompoundButton, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = CompoundButton_OnCheckedChangeListener::implement(fn(
      btn,
      checked,
    ) {
      match btn {
        Some(b) => handler(b, checked)
        None => ()
      }
    })
    self.set_on_checked_change_listener(Some(listener))
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(b) =>
          b.set_on_checked_change_listener(
            (None : CompoundButton_OnCheckedChangeListener?),
          )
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
/// Registers a checked-state change handler on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener (`None`).
pub fn CheckBox::on_checked_change(
  self : CheckBox,
  handler : (CompoundButton, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_compound_button().on_checked_change(handler)
}

///|
/// Registers a checked-state change handler on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener (`None`).
pub fn Switch::on_checked_change(
  self : Switch,
  handler : (CompoundButton, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_compound_button().on_checked_change(handler)
}

///|
/// Registers a checked-state change handler on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener (`None`).
pub fn RadioButton::on_checked_change(
  self : RadioButton,
  handler : (CompoundButton, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_compound_button().on_checked_change(handler)
}

///|
/// Registers a checked-state change handler on `self` and returns a
/// `Subscription` whose `cancel()` clears the listener (`None`).
pub fn ToggleButton::on_checked_change(
  self : ToggleButton,
  handler : (CompoundButton, Bool) -> Unit,
) -> @JniRuntime.Subscription {
  self.as_compound_button().on_checked_change(handler)
}
