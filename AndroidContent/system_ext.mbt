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
let openable_display_name : String = "_display_name"

///|
let openable_size : String = "_size"

///|
let document_mime_type : String = "mime_type"

///|
let document_mime_type_dir : String = "vnd.android.document/directory"

///|
let saf_chunk_cap : Int32 = 8192

///|
let saf_out_prealloc_cap : Int32 = 65536

///|
let m_cursor_close : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"close", b"()V", false,
)

///|
let m_cursor_move_to_first : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"moveToFirst", b"()Z", false,
)

///|
let m_cursor_get_column_index : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"getColumnIndex", b"(Ljava/lang/String;)I", false,
)

///|
let m_cursor_is_null : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"isNull", b"(I)Z", false,
)

///|
let m_cursor_get_string : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"getString", b"(I)Ljava/lang/String;", false,
)

///|
let m_cursor_get_long : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"android/database/Cursor", b"getLong", b"(I)J", false,
)

///|
let m_file_channel_position : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"java/nio/channels/FileChannel", b"position", b"(J)Ljava/nio/channels/FileChannel;",
  false,
)

///|
fn make_str_array(
  cols : Array[String],
) -> @JniRuntime.JObjectArray[@JavaLang.JString]? {
  let items : Array[@JavaLang.JString?] = []
  for col in cols {
    match @JniRuntime.jstring(col) {
      Some(obj) => items.push(Some(@JavaLang.JString::from_jobject(obj)))
      None => return None
    }
  }
  @JniRuntime.JObjectArray::from_array(items)
}

///|
fn cursor_column_index(
  cursor : @JniRuntime.JObject,
  col : String,
) -> Int32 raise @JniRuntime.JniError {
  let jcol = match @JniRuntime.jstring(col) {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  let idx = m_cursor_get_column_index.invoke_i32_obj(cursor, jcol)
  @JniRuntime.check_jni()
  idx
}

///|
fn cursor_get_non_empty_string(
  cursor : @JniRuntime.JObject,
  col : String,
) -> String? raise @JniRuntime.JniError {
  let idx = cursor_column_index(cursor, col)
  if idx < 0 {
    return None
  }
  let is_null = m_cursor_is_null.invoke_bool_i32(cursor, idx)
  @JniRuntime.check_jni()
  if is_null {
    return None
  }
  let v = m_cursor_get_string.invoke_string_i32(cursor, idx)
  @JniRuntime.check_jni()
  match v {
    Some(s) if s.length() > 0 => Some(s)
    _ => None
  }
}

///|
fn is_dir_mime_type(mime : String) -> Bool {
  mime == document_mime_type_dir
}

///|
fn clamp_read_limit(max_len : Int32, remaining_bytes : Int64) -> Int32 {
  if remaining_bytes <= 0L || max_len <= 0 {
    return 0
  }
  let max_i64 = max_len.to_int64()
  if remaining_bytes < max_i64 {
    remaining_bytes.to_int()
  } else {
    max_len
  }
}

///|
fn discard_chunk_cap(remaining_skip : Int64) -> Int32 {
  if remaining_skip <= 0L {
    return 0
  }
  let cap_i64 = saf_chunk_cap.to_int64()
  if remaining_skip < cap_i64 {
    remaining_skip.to_int()
  } else {
    saf_chunk_cap
  }
}

///|
fn range_out_capacity(max_len : Int32) -> Int32 {
  if max_len <= 0 {
    return 0
  }
  if max_len < saf_out_prealloc_cap {
    max_len
  } else {
    saf_out_prealloc_cap
  }
}

///|
/// Queries display name and byte size for a content or file `Uri`.
///
/// Queries `OpenableColumns` (`_display_name` and `_size`) via
/// `ContentResolver.query`, closing the `Cursor` before returning, and falls
/// back to `ContentResolver.openAssetFileDescriptor(uri, "r").getLength()` if
/// the byte size is still unavailable (ignoring descriptor-open errors such as
/// `FileNotFoundException` on directory, tree, virtual, or newly created URIs
/// so any extracted display name is preserved). Returns `(None, None)` safely
/// on non-Android hosts without a JVM.
pub fn[C : IsContext, U : @AndroidNet.IsUri] query_uri_meta(
  ctx : C,
  uri : U,
) -> (String?, Int64?) raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    return (None, None)
  }
  let resolver = ctx.as_context().content_resolver()
  let mut name : String? = None
  let mut size : Int64? = None
  let projection = make_str_array([openable_display_name, openable_size])
  match resolver.query(uri, projection, None, None, None) {
    Some(cursor) => {
      defer {
        m_cursor_close.invoke_void_0(cursor)
        @JniRuntime.check_jni() catch {
          _ => ()
        }
      }
      @JniRuntime.check_jni()
      if m_cursor_move_to_first.invoke_bool_0(cursor) {
        @JniRuntime.check_jni()
        name = cursor_get_non_empty_string(cursor, openable_display_name)
        let size_col = cursor_column_index(cursor, openable_size)
        if size_col >= 0 {
          let is_null = m_cursor_is_null.invoke_bool_i32(cursor, size_col)
          @JniRuntime.check_jni()
          if !is_null {
            let v = m_cursor_get_long.invoke_i64_i32(cursor, size_col)
            @JniRuntime.check_jni()
            if v >= 0L {
              size = Some(v)
            }
          }
        }
      } else {
        @JniRuntime.check_jni()
      }
    }
    None => @JniRuntime.check_jni()
  }
  if size is None {
    try {
      match resolver.open_asset_file_descriptor(uri, "r") {
        Some(afd) => {
          defer (afd.close() catch { _ => () })
          let len = afd.length()
          @JniRuntime.check_jni()
          if len >= 0L {
            size = Some(len)
          }
        }
        None => ()
      }
    } catch {
      _ => ()
    }
  }
  (name, size)
}

///|
/// Queries whether a `content://` `Uri` represents a document directory by
/// inspecting `DocumentsContract.Document.COLUMN_MIME_TYPE` (`"mime_type"`) via
/// `ContentResolver.query`, closing the `Cursor` before returning.
///
/// Returns `Some(true)` when `mime_type == "vnd.android.document/directory"`,
/// `Some(false)` when a non-empty `mime_type` differs, and `None` safely on
/// non-Android hosts, unsupported URIs, missing `mime_type`, or query errors.
pub fn[C : IsContext, U : @AndroidNet.IsUri] query_uri_is_dir(
  ctx : C,
  uri : U,
) -> Bool? {
  if !@JniRuntime.is_android() {
    return None
  }
  try {
    let resolver = ctx.as_context().content_resolver()
    let projection = make_str_array([document_mime_type])
    match resolver.query(uri, projection, None, None, None) {
      Some(cursor) => {
        defer {
          m_cursor_close.invoke_void_0(cursor)
          @JniRuntime.check_jni() catch {
            _ => ()
          }
        }
        @JniRuntime.check_jni()
        if m_cursor_move_to_first.invoke_bool_0(cursor) {
          @JniRuntime.check_jni()
          match cursor_get_non_empty_string(cursor, document_mime_type) {
            Some(mime) => Some(is_dir_mime_type(mime))
            None => None
          }
        } else {
          @JniRuntime.check_jni()
          None
        }
      }
      None => {
        @JniRuntime.check_jni()
        None
      }
    }
  } catch {
    _ => None
  }
}

///|
fn read_stream_bounded(
  stream : @JavaIo.InputStream,
  max_len : Int32,
) -> Bytes raise @JniRuntime.JniError {
  if max_len <= 0 {
    return b""
  }
  let buf_cap = if max_len < saf_chunk_cap { max_len } else { saf_chunk_cap }
  let buf = match @JniRuntime.JByteArray::make(buf_cap) {
    Some(b) => b
    None => raise @JniRuntime.Missing
  }
  let out : Array[Byte] = Array(capacity=range_out_capacity(max_len))
  let mut remaining = max_len
  while remaining > 0 {
    let want = if remaining < buf_cap { remaining } else { buf_cap }
    let n = stream.read_array_byte_int_int(buf, 0, want)
    if n <= 0 {
      break
    }
    let take = if n < remaining { n } else { remaining }
    let chunk = buf.clamped_view(start=0, end=take)
    for i in 0..<chunk.length() {
      out.push(chunk[i])
    }
    remaining -= take
  }
  Bytes::from_array(out)
}

///|
fn[U : @AndroidNet.IsUri] try_read_uri_range_seekable(
  resolver : ContentResolver,
  uri : U,
  offset : Int64,
  max_len : Int32,
) -> Bytes? {
  try {
    let afd = match resolver.open_asset_file_descriptor(uri, "r") {
      Some(fd) => fd
      None => return None
    }
    defer (afd.close() catch { _ => () })
    let start_offset = afd.start_offset()
    let afd_len = afd.length()
    if start_offset < 0L {
      return None
    }
    if afd_len >= 0L && offset >= afd_len {
      return Some(b"")
    }
    if offset > 0x7fffffffffffffffL - start_offset {
      return None
    }
    let fis = match afd.create_input_stream() {
      Some(s) => s
      None => return None
    }
    defer (fis.close() catch { _ => () })
    let ch = match fis.channel() {
      Some(c) => {
        @JniRuntime.check_jni()
        c
      }
      None => {
        @JniRuntime.check_jni()
        return None
      }
    }
    ignore(
      m_file_channel_position.invoke_obj_i64(
        ch.as_jobject(),
        start_offset + offset,
      ),
    )
    @JniRuntime.check_jni()
    let read_limit = if afd_len >= 0L {
      clamp_read_limit(max_len, afd_len - offset)
    } else {
      max_len
    }
    Some(read_stream_bounded(fis.as_input_stream(), read_limit))
  } catch {
    _ => None
  }
}

///|
/// Reads up to `max_len` bytes starting at byte `offset` from a content or
/// file `Uri`. When `offset > 0L`, tries an O(1) seekable fastpath via
/// `AssetFileDescriptor.createInputStream()` + `FileChannel.position`, falling
/// back cleanly to `ContentResolver.openInputStream` (with `skip` + chunked
/// discard reads) for non-seekable streams or providers. Always closes Java
/// descriptors and streams before returning or raising.
///
/// Returns `b""` when `offset < 0L` or `max_len <= 0`, and raises
/// `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn[C : IsContext, U : @AndroidNet.IsUri] read_uri_range(
  ctx : C,
  uri : U,
  offset : Int64,
  max_len : Int32,
) -> Bytes raise @JniRuntime.JniError {
  if offset < 0L || max_len <= 0 {
    return b""
  }
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let resolver = ctx.as_context().content_resolver()
  if offset > 0L {
    match try_read_uri_range_seekable(resolver, uri, offset, max_len) {
      Some(bytes) => return bytes
      None => ()
    }
  }
  let stream = match resolver.open_input_stream(uri) {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  defer (stream.close() catch { _ => () })
  let mut discard_buf : @JniRuntime.JByteArray? = None
  let mut remaining_skip = offset
  while remaining_skip > 0L {
    let skipped = stream.skip(remaining_skip)
    if skipped > 0L {
      if skipped >= remaining_skip {
        remaining_skip = 0L
      } else {
        remaining_skip -= skipped
      }
    } else {
      let dbuf = match discard_buf {
        Some(b) => b
        None => {
          let cap = discard_chunk_cap(remaining_skip)
          let b = match @JniRuntime.JByteArray::make(cap) {
            Some(arr) => arr
            None => raise @JniRuntime.Missing
          }
          discard_buf = Some(b)
          b
        }
      }
      let buf_len = dbuf.length()
      let want = if remaining_skip < buf_len.to_int64() {
        remaining_skip.to_int()
      } else {
        buf_len
      }
      let n = stream.read_array_byte_int_int(dbuf, 0, want)
      if n <= 0 {
        return b""
      }
      remaining_skip -= n.to_int64()
    }
  }
  read_stream_bounded(stream, max_len)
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
/// Writes `data` to a content or file `Uri` via
/// `ContentResolver.openOutputStream(uri, "wt")` (falling back to
/// `openOutputStream(uri)` when `"wt"` is unsupported), flushing and closing
/// the Java `OutputStream` before returning or raising.
pub fn[C : IsContext, U : @AndroidNet.IsUri] write_uri_bytes(
  ctx : C,
  uri : U,
  data : Bytes,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let resolver = ctx.as_context().content_resolver()
  let stream = match
    (resolver.open_output_stream_string(uri, "wt") catch { _ => None }) {
    Some(s) => s
    None =>
      match resolver.open_output_stream(uri) {
        Some(s) => s
        None => raise @JniRuntime.Missing
      }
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
