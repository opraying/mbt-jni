///|
/// - **Overlay**: raii-async

///|
/// Read plain text from the system clipboard, or `None` if empty / unavailable.
pub fn[C : IsContext] clipboard_text(
  ctx : C,
) -> String? raise @JniRuntime.JniError {
  let c = ctx.as_context()
  let svc = c.get_system_service(Context_CLIPBOARD_SERVICE)
  @JniRuntime.check_jni()
  let cm = match svc {
    Some(obj) =>
      match ClipboardManager::cast(obj) {
        Some(m) => m
        None => return None
      }
    None => return None
  }
  if !cm.has_primary_clip() {
    @JniRuntime.check_jni()
    return None
  }
  let clip = match cm.primary_clip() {
    Some(p) => p
    None => {
      @JniRuntime.check_jni()
      return None
    }
  }
  if clip.item_count() <= 0 {
    return None
  }
  match clip.get_item_at(0) {
    Some(item) =>
      match item.coerce_to_text(c) {
        Some(cs) => {
          @JniRuntime.check_jni()
          Some(cs.to_string())
        }
        None => {
          @JniRuntime.check_jni()
          None
        }
      }
    None => {
      @JniRuntime.check_jni()
      None
    }
  }
}

///|
/// Copy plain text `text` to the system clipboard with optional `label`.
pub fn[C : IsContext] set_clipboard_text(
  ctx : C,
  text : String,
  label? : String = "",
) -> Unit raise @JniRuntime.JniError {
  let c = ctx.as_context()
  let svc = c.get_system_service(Context_CLIPBOARD_SERVICE)
  @JniRuntime.check_jni()
  let cm = match svc {
    Some(obj) =>
      match ClipboardManager::cast(obj) {
        Some(m) => m
        None => raise @JniRuntime.Missing
      }
    None => raise @JniRuntime.Missing
  }
  match ClipData::new_plain_text(label, text) {
    Some(clip) => {
      cm.set_primary_clip(clip)
      @JniRuntime.check_jni()
    }
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
}

///|
/// True when the system clipboard currently holds non-empty text.
pub fn[C : IsContext] has_clipboard_text(
  ctx : C,
) -> Bool raise @JniRuntime.JniError {
  match clipboard_text(ctx) {
    Some(s) => s.length() > 0
    None => false
  }
}

///|
/// Register a listener for primary-clip changes on `self` and return a
/// `Subscription` whose `cancel()` removes the listener.
pub fn ClipboardManager::on_primary_clip_changed(
  self : ClipboardManager,
  handler : () -> Unit,
) -> @JniRuntime.Subscription {
  let weak_cm = @JniRuntime.WeakRef::new(self)
  try {
    let listener = ClipboardManager_OnPrimaryClipChangedListener::implement(fn() {
      handler()
    })
    let weak_listener = @JniRuntime.WeakRef::new(listener)
    self.add_primary_clip_changed_listener(listener)
    @JniRuntime.Subscription::new(fn() {
      match (weak_cm.get(), weak_listener.get()) {
        (Some(cm), Some(l)) => cm.remove_primary_clip_changed_listener(l)
        _ => ()
      }
    })
  } catch {
    _ => @JniRuntime.Subscription::empty()
  }
}

///|
/// True when the device configuration currently uses night / dark UI mode.
pub fn[C : IsContext] is_dark_mode(ctx : C) -> Bool raise @JniRuntime.JniError {
  let cfg = ctx.as_context().resources().configuration()
  @JniRuntime.check_jni()
  match cfg {
    Some(c) =>
      (c.get_ui_mode() & @AndroidContentRes.Configuration_UI_MODE_NIGHT_MASK) ==
      @AndroidContentRes.Configuration_UI_MODE_NIGHT_YES
    None => raise @JniRuntime.Missing
  }
}
