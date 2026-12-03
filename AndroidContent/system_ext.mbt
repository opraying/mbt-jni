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
  label~ : String = "",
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

///|
fn get_vibrator(ctx : Context) -> @AndroidOs.Vibrator? {
  match ctx.get_system_service(Context_VIBRATOR_SERVICE) {
    Some(obj) => @AndroidOs.Vibrator::cast(obj)
    None => None
  }
}

///|
/// True when the Android device reports a hardware vibrator.
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : IsContext] has_vibrator(ctx : C) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match get_vibrator(ctx.as_context()) {
    Some(vib) => vib.has_vibrator()
    None => false
  }
}

///|
/// Triggers a one-shot haptic vibration for `duration_ms` milliseconds with
/// `amplitude` (default `VibrationEffect_DEFAULT_AMPLITUDE`).
/// Returns `false` safely on non-Android hosts or devices without a vibrator.
pub fn[C : IsContext] vibrate_one_shot(
  ctx : C,
  duration_ms : Int64,
  amplitude~ : Int32 = @AndroidOs.VibrationEffect_DEFAULT_AMPLITUDE,
) -> Bool {
  if !@JniRuntime.is_android() || duration_ms <= 0L {
    return false
  }
  match get_vibrator(ctx.as_context()) {
    Some(vib) => {
      if !vib.has_vibrator() {
        return false
      }
      match
        @AndroidOs.VibrationEffect::create_one_shot(duration_ms, amplitude) {
        Some(eff) => vib.vibrate_vibration_effect(eff)
        None => vib.vibrate(duration_ms)
      }
      @JniRuntime.check_jni() catch {
        _ => return false
      }
      true
    }
    None => false
  }
}

///|
/// Triggers a predefined system haptic effect (e.g.
/// `@AndroidOs.VibrationEffect_EFFECT_CLICK`, `EFFECT_TICK`,
/// `EFFECT_HEAVY_CLICK`, `EFFECT_DOUBLE_CLICK`) on API 29+, falling back to
/// a short one-shot pulse on API 26–28.
/// Returns `false` safely on non-Android hosts or devices without a vibrator.
pub fn[C : IsContext] vibrate_predefined(ctx : C, effect_id : Int32) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match get_vibrator(ctx.as_context()) {
    Some(vib) => {
      if !vib.has_vibrator() {
        return false
      }
      if @AndroidOs.VibrationEffect::create_predefined_available() {
        let eff = @AndroidOs.VibrationEffect::create_predefined(effect_id) catch {
          _ => return vibrate_one_shot(ctx, 20L)
        }
        vib.vibrate_vibration_effect(eff)
        @JniRuntime.check_jni() catch {
          _ => return false
        }
        true
      } else {
        vibrate_one_shot(ctx, 20L)
      }
    }
    None => false
  }
}

///|
/// Reads all bytes from a content or file `Uri` via `ContentResolver.openInputStream`,
/// always closing the Java `InputStream` before returning or raising.
pub fn[C : IsContext, U : @AndroidNet.IsUri] read_uri_bytes(
  ctx : C,
  uri : U,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let resolver = ctx.as_context().content_resolver()
  let stream = match resolver.open_input_stream(uri) {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  defer (stream.close() catch { _ => () })
  let buf = match @JniRuntime.JByteArray::make(8192) {
    Some(b) => b
    None => raise @JniRuntime.Missing
  }
  let out : Array[Byte] = []
  while true {
    let n = stream.read_array_byte(buf)
    if n <= 0 {
      break
    }
    let chunk = buf.clamped_view(start=0, end=n)
    for i in 0..<chunk.length() {
      out.push(chunk[i])
    }
  }
  Bytes::from_array(out)
}

///|
/// Writes `data` to a content or file `Uri` via `ContentResolver.openOutputStream`,
/// flushing and closing the Java `OutputStream` before returning or raising.
pub fn[C : IsContext, U : @AndroidNet.IsUri] write_uri_bytes(
  ctx : C,
  uri : U,
  data : Bytes,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let resolver = ctx.as_context().content_resolver()
  let stream = match resolver.open_output_stream(uri) {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  defer (stream.close() catch { _ => () })
  let arr = @JniRuntime.JByteArray::of_bytes(data[:])
  stream.write(arr)
  stream.flush()
}

///|
/// Opens `uri` via `ContentResolver.openFileDescriptor(uri, mode)` and detaches
/// the native POSIX file descriptor (`ParcelFileDescriptor.detachFd()`).
/// The caller owns the returned fd and is responsible for closing it.
pub fn[C : IsContext, U : @AndroidNet.IsUri] detach_uri_fd(
  ctx : C,
  uri : U,
  mode~ : String = "r",
) -> Int32 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let resolver = ctx.as_context().content_resolver()
  let pfd = match resolver.open_file_descriptor(uri, mode) {
    Some(fd) => fd
    None => raise @JniRuntime.Missing
  }
  let fd = pfd.detach_fd()
  @JniRuntime.check_jni()
  fd
}

///|
/// Launches the Android share sheet (`Intent.ACTION_SEND` wrapped in
/// `Intent.createChooser`) for plain text with optional `subject` and
/// `chooser_title`.
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : IsContext] share_text(
  ctx : C,
  text : String,
  subject~ : String = "",
  chooser_title~ : String = "",
) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  let send = Intent::new_string(Intent_ACTION_SEND)
  ignore(send.set_type(Some("text/plain")))
  ignore(send.put_extra(Intent_EXTRA_TEXT, Some(text)))
  if subject != "" {
    ignore(send.put_extra(Intent_EXTRA_SUBJECT, Some(subject)))
  }
  let chooser = match Intent::create_chooser(send, chooser_title) {
    Some(c) => c
    None => send
  }
  ignore(chooser.add_flags(Intent_FLAG_ACTIVITY_NEW_TASK))
  ctx.as_context().start_activity(chooser)
  @JniRuntime.check_jni() catch {
    _ => return false
  }
  true
}

///|
/// True when the Android device configuration reports a watch form factor
/// (`Configuration.UI_MODE_TYPE_WATCH`, i.e. Wear OS).
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : IsContext] is_watch_device(ctx : C) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match ctx.as_context().resources().configuration() {
    Some(c) =>
      (c.get_ui_mode() & @AndroidContentRes.Configuration_UI_MODE_TYPE_MASK) ==
      @AndroidContentRes.Configuration_UI_MODE_TYPE_WATCH
    None => false
  }
}

///|
/// True when the Android device configuration reports a round screen
/// (`Configuration.isScreenRound()`, common on circular Wear OS watches).
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : IsContext] is_screen_round(ctx : C) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match ctx.as_context().resources().configuration() {
    Some(c) => c.is_screen_round()
    None => false
  }
}
