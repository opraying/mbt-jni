///|
/// - **Overlay**: raii-async

///|
priv struct TextChangeWatcher {
  weak_view : @JniRuntime.WeakRef[TextView]
  handler : (TextView, String) -> Unit
}

///|
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with fn before_text_changed(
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
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with fn on_text_changed(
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
impl @AndroidText.TextWatcherImpl for TextChangeWatcher with fn after_text_changed(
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
    let watcher = @AndroidText.TextWatcher::from_impl(TextChangeWatcher::{
      weak_view,
      handler,
    })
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
  self
  .as_text_view()
  .on_text_changed(fn(tv, s) {
    match EditText::cast(tv) {
      Some(et) => handler(et, s)
      None => ()
    }
  })
}

///|
/// Registers an editor-action submit handler on `self` via
/// `TextView_OnEditorActionListener`, invoking `handler(action_id, current_text)`.
/// Returns a `Subscription` whose `cancel()` clears the listener (`null`).
/// Returns an inactive `Subscription::empty()` safely on host.
pub fn EditText::on_submit(
  self : EditText,
  handler : (Int32, String) -> Bool,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = TextView_OnEditorActionListener::implement(fn(
      tv,
      action_id,
      _event,
    ) {
      let current_text = match tv {
        Some(view) =>
          match view.text() {
            Some(cs) => cs.to_string_()
            None => ""
          }
        None =>
          match weak.get() {
            Some(et) =>
              match et.text() {
                Some(ed) => ed.to_string_()
                None => ""
              }
            None => ""
          }
      }
      handler(action_id, current_text)
    })
    self.set_on_editor_action_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(et) =>
          et.set_on_editor_action_listener(
            TextView_OnEditorActionListener::from_jobject(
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
/// Returns the current selection range `(start, end)` normalized so both bounds
/// are non-negative and `start <= end`. Returns `(0, 0)` safely on host.
pub fn EditText::selection_range(self : EditText) -> (Int32, Int32) {
  if !@JniRuntime.is_android() {
    return (0, 0)
  }
  let tv = self.as_text_view()
  let raw_start = tv.selection_start()
  let raw_end = tv.selection_end()
  let start = if raw_start < 0 { 0 } else { raw_start }
  let end = if raw_end < 0 { 0 } else { raw_end }
  if start <= end {
    (start, end)
  } else {
    (end, start)
  }
}

///|
/// Sets the selection range `[start, stop)` on `self` (clamping negative bounds
/// to `0`). Safe no-op on host without a JVM.
pub fn EditText::set_selection_range(
  self : EditText,
  start : Int32,
  stop : Int32,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  let s = if start < 0 { 0 } else { start }
  let e = if stop < 0 { 0 } else { stop }
  self.set_selection_int(s, e)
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

///|
/// Adds a menu item to `self`'s underlying `Menu` and returns the created
/// `MenuItem` (or `None` when the menu is unavailable or running on host).
pub fn PopupMenu::add_item(
  self : PopupMenu,
  title : String,
  id~ : Int32 = 0,
  group_id~ : Int32 = 0,
  order~ : Int32 = 0,
) -> @AndroidView.MenuItem? {
  if !@JniRuntime.is_android() {
    return None
  }
  match self.menu() {
    Some(menu) => menu.add_int_int_int_char_sequence(group_id, id, order, title)
    None => None
  }
}

///|
/// Registers a menu item click handler on `self` and returns a `Subscription`
/// whose `cancel()` clears the listener (`set_on_menu_item_click_listener(null)`).
/// Returns an inactive `Subscription::empty()` safely on host.
pub fn PopupMenu::on_item_click(
  self : PopupMenu,
  handler : (@AndroidView.MenuItem) -> Bool,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = PopupMenu_OnMenuItemClickListener::implement(fn(item) {
      match item {
        Some(mi) => handler(mi)
        None => false
      }
    })
    self.set_on_menu_item_click_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(pm) =>
          pm.set_on_menu_item_click_listener(
            PopupMenu_OnMenuItemClickListener::from_jobject(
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
/// Registers a dismiss handler on `self` and returns a `Subscription` whose
/// `cancel()` clears the listener (`set_on_dismiss_listener(null)`).
/// Returns an inactive `Subscription::empty()` safely on host.
pub fn PopupMenu::on_dismiss(
  self : PopupMenu,
  handler : (PopupMenu) -> Unit,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let weak = @JniRuntime.WeakRef::new(self)
  try {
    let listener = PopupMenu_OnDismissListener::implement(fn(menu) {
      match menu {
        Some(pm) => handler(pm)
        None => ()
      }
    })
    self.set_on_dismiss_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match weak.get() {
        Some(pm) =>
          pm.set_on_dismiss_listener(
            PopupMenu_OnDismissListener::from_jobject(@JniRuntime.null_object()),
          )
        None => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}
