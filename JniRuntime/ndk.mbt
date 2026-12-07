///|
extern "C" fn jni_ndk_supported() -> Int32 = "jni_ndk_supported"

///|
#borrow(asset_manager)
extern "C" fn jni_ndk_asset_manager_from_java(
  asset_manager : JObject,
) -> UInt64 = "jni_ndk_asset_manager_from_java"

///|
#borrow(asset_manager, path, out_meta)
extern "C" fn jni_ndk_asset_open_fd(
  asset_manager : JObject,
  path : Bytes,
  out_meta : FixedArray[Int64],
) -> Int32 = "jni_ndk_asset_open_fd"

///|
#borrow(asset_manager, path, out_ok)
extern "C" fn jni_ndk_asset_read_bytes(
  asset_manager : JObject,
  path : Bytes,
  out_ok : FixedArray[Int32],
) -> Bytes = "jni_ndk_asset_read_bytes"

///|
#borrow(surface)
extern "C" fn jni_ndk_native_window_from_surface(surface : JObject) -> UInt64 = "jni_ndk_native_window_from_surface"

///|
extern "C" fn jni_ndk_native_window_width(window_ptr : UInt64) -> Int32 = "jni_ndk_native_window_width"

///|
extern "C" fn jni_ndk_native_window_height(window_ptr : UInt64) -> Int32 = "jni_ndk_native_window_height"

///|
extern "C" fn jni_ndk_native_window_format(window_ptr : UInt64) -> Int32 = "jni_ndk_native_window_format"

///|
extern "C" fn jni_ndk_native_window_set_buffers_geometry(
  window_ptr : UInt64,
  width : Int32,
  height : Int32,
  format : Int32,
) -> Int32 = "jni_ndk_native_window_set_buffers_geometry"

///|
extern "C" fn jni_ndk_native_window_release(window_ptr : UInt64) -> Unit = "jni_ndk_native_window_release"

///|
priv type NativeWindowHandle

///|
#borrow(surface)
extern "C" fn jni_ndk_nw_from_surface(surface : JObject) -> NativeWindowHandle = "jni_ndk_nw_from_surface"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_width(handle : NativeWindowHandle) -> Int32 = "jni_ndk_nw_width"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_height(handle : NativeWindowHandle) -> Int32 = "jni_ndk_nw_height"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_format(handle : NativeWindowHandle) -> Int32 = "jni_ndk_nw_format"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_set_buffers_geometry(
  handle : NativeWindowHandle,
  width : Int32,
  height : Int32,
  format : Int32,
) -> Int32 = "jni_ndk_nw_set_buffers_geometry"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_raw_ptr(handle : NativeWindowHandle) -> UInt64 = "jni_ndk_nw_raw_ptr"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_close(handle : NativeWindowHandle) -> Unit = "jni_ndk_nw_close"

///|
#borrow(handle)
extern "C" fn jni_ndk_nw_is_closed(handle : NativeWindowHandle) -> Int32 = "jni_ndk_nw_is_closed"

///|
#borrow(handle, src)
extern "C" fn jni_ndk_nw_present_rgba(
  handle : NativeWindowHandle,
  src : Bytes,
  src_offset : Int32,
  src_len : Int32,
  width : Int32,
  height : Int32,
  src_stride_bytes : Int32,
) -> Int32 = "jni_ndk_nw_present_rgba"

///|
priv struct VSyncBox {
  handler : (Int64) -> Unit
}

///|
#borrow(box)
extern "C" fn jni_ndk_post_vsync(
  invoke : FuncRef[(VSyncBox, Int64) -> Unit],
  box : VSyncBox,
) -> Int32 = "jni_ndk_post_vsync"

///|
#borrow(bitmap, out_info)
extern "C" fn jni_ndk_bitmap_info(
  bitmap : JObject,
  out_info : FixedArray[Int32],
) -> Int32 = "jni_ndk_bitmap_info"

///|
#borrow(bitmap, dst, out_info)
extern "C" fn jni_ndk_bitmap_read_pixels(
  bitmap : JObject,
  dst : FixedArray[Byte],
  dst_offset : Int32,
  out_info : FixedArray[Int32],
) -> Int32 = "jni_ndk_bitmap_read_pixels"

///|
#borrow(bitmap, src, out_info)
extern "C" fn jni_ndk_bitmap_write_pixels(
  bitmap : JObject,
  src : Bytes,
  src_offset : Int32,
  src_len : Int32,
  out_info : FixedArray[Int32],
) -> Int32 = "jni_ndk_bitmap_write_pixels"

///|
#borrow(bitmap, dst_buf, out_info)
extern "C" fn jni_ndk_bitmap_blit_direct(
  bitmap : JObject,
  dst_buf : JObject,
  out_info : FixedArray[Int32],
) -> Int32 = "jni_ndk_bitmap_blit_direct"

///|
#borrow(src)
extern "C" fn jni_ndk_native_window_present_rgba(
  window_ptr : UInt64,
  src : Bytes,
  src_offset : Int32,
  src_len : Int32,
  width : Int32,
  height : Int32,
  src_stride_bytes : Int32,
) -> Int32 = "jni_ndk_native_window_present_rgba"

///|
priv type HardwareBufferHandle

///|
extern "C" fn jni_ndk_hwbuf_alloc(
  width : Int32,
  height : Int32,
  layers : Int32,
  format : Int32,
  usage : UInt64,
) -> HardwareBufferHandle = "jni_ndk_hwbuf_alloc"

///|
#borrow(hb_obj)
extern "C" fn jni_ndk_hwbuf_from_java(hb_obj : JObject) -> HardwareBufferHandle = "jni_ndk_hwbuf_from_java"

///|
#borrow(handle)
extern "C" fn jni_ndk_hwbuf_to_java(
  handle : HardwareBufferHandle,
) -> NullableObject = "jni_ndk_hwbuf_to_java"

///|
#borrow(handle, out_i32, out_u64)
extern "C" fn jni_ndk_hwbuf_describe(
  handle : HardwareBufferHandle,
  out_i32 : FixedArray[Int32],
  out_u64 : FixedArray[UInt64],
) -> Int32 = "jni_ndk_hwbuf_describe"

///|
#borrow(handle)
extern "C" fn jni_ndk_hwbuf_raw_ptr(handle : HardwareBufferHandle) -> UInt64 = "jni_ndk_hwbuf_raw_ptr"

///|
#borrow(handle, dst)
extern "C" fn jni_ndk_hwbuf_read_bytes(
  handle : HardwareBufferHandle,
  dst : FixedArray[Byte],
  dst_offset : Int32,
) -> Int32 = "jni_ndk_hwbuf_read_bytes"

///|
#borrow(handle, src)
extern "C" fn jni_ndk_hwbuf_write_bytes(
  handle : HardwareBufferHandle,
  src : Bytes,
  src_offset : Int32,
  src_len : Int32,
) -> Int32 = "jni_ndk_hwbuf_write_bytes"

///|
#borrow(handle)
extern "C" fn jni_ndk_hwbuf_close(handle : HardwareBufferHandle) -> Unit = "jni_ndk_hwbuf_close"

///|
#borrow(handle)
extern "C" fn jni_ndk_hwbuf_is_closed(handle : HardwareBufferHandle) -> Int32 = "jni_ndk_hwbuf_is_closed"

///|
extern "C" fn jni_ndk_sensor_available(sensor_type : Int32) -> Int32 = "jni_ndk_sensor_available"

///|
priv type SensorStreamHandle

///|
extern "C" fn jni_ndk_sensor_open(
  sensor_type : Int32,
  sampling_period_us : Int32,
) -> SensorStreamHandle = "jni_ndk_sensor_open"

///|
#borrow(box)
extern "C" fn jni_ndk_sensor_open_cb(
  sensor_type : Int32,
  sampling_period_us : Int32,
  invoke : FuncRef[(LooperFdBox, Int32, Int32) -> Int32],
  box : LooperFdBox,
) -> SensorStreamHandle = "jni_ndk_sensor_open_cb"

///|
#borrow(handle)
extern "C" fn jni_ndk_sensor_raw_state(handle : SensorStreamHandle) -> UInt64 = "jni_ndk_sensor_raw_state"

///|
#borrow(handle, out_meta, out_ts, out_vals)
extern "C" fn jni_ndk_sensor_poll(
  handle : SensorStreamHandle,
  max_events : Int32,
  out_meta : FixedArray[Int32],
  out_ts : FixedArray[Int64],
  out_vals : FixedArray[Float],
) -> Int32 = "jni_ndk_sensor_poll"

///|
#borrow(out_meta, out_ts, out_vals)
extern "C" fn jni_ndk_sensor_poll_raw(
  raw_st : UInt64,
  max_events : Int32,
  out_meta : FixedArray[Int32],
  out_ts : FixedArray[Int64],
  out_vals : FixedArray[Float],
) -> Int32 = "jni_ndk_sensor_poll_raw"

///|
#borrow(handle)
extern "C" fn jni_ndk_sensor_close(handle : SensorStreamHandle) -> Unit = "jni_ndk_sensor_close"

///|
#borrow(handle)
extern "C" fn jni_ndk_sensor_is_closed(handle : SensorStreamHandle) -> Int32 = "jni_ndk_sensor_is_closed"

///|
priv struct LooperFdBox {
  handler : (Int32, Int32) -> Bool
}

///|
priv type LooperWatchHandle

///|
#borrow(box)
extern "C" fn jni_ndk_looper_watch_fd(
  fd : Int32,
  events : Int32,
  invoke : FuncRef[(LooperFdBox, Int32, Int32) -> Int32],
  box : LooperFdBox,
) -> LooperWatchHandle = "jni_ndk_looper_watch_fd"

///|
#borrow(handle)
extern "C" fn jni_ndk_looper_watch_is_active(
  handle : LooperWatchHandle,
) -> Int32 = "jni_ndk_looper_watch_is_active"

///|
#borrow(handle)
extern "C" fn jni_ndk_looper_watch_close(handle : LooperWatchHandle) -> Unit = "jni_ndk_looper_watch_close"

///|
#borrow(name)
extern "C" fn jni_ndk_shared_memory_create(name : Bytes, size : Int32) -> Int32 = "jni_ndk_shared_memory_create"

///|
extern "C" fn jni_ndk_shared_memory_size(fd : Int32) -> Int64 = "jni_ndk_shared_memory_size"

///|
extern "C" fn jni_ndk_shared_memory_set_prot(fd : Int32, prot : Int32) -> Int32 = "jni_ndk_shared_memory_set_prot"

///|
#borrow(event, out_hdr, out_time, out_axes, out_ptr_meta, out_ptr_vals, out_hist_xy)
extern "C" fn jni_ndk_motion_event_read(
  event : JObject,
  include_history : Int32,
  out_hdr : FixedArray[Int32],
  out_time : FixedArray[Int64],
  out_axes : FixedArray[Float],
  max_ptrs : Int32,
  out_ptr_meta : FixedArray[Int32],
  out_ptr_vals : FixedArray[Float],
  max_hist_floats : Int32,
  out_hist_xy : FixedArray[Float],
) -> Int32 = "jni_ndk_motion_event_read"

///|
fn ndk_c_utf8(path : String) -> Bytes? {
  let buf : Array[Byte] = []
  for c in path {
    let cp = c.to_int()
    if cp == 0 {
      return None
    }
    if cp < 0x80 {
      buf.push(cp.to_byte())
    } else if cp < 0x800 {
      buf.push((0xC0 | (cp >> 6)).to_byte())
      buf.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      buf.push((0xE0 | (cp >> 12)).to_byte())
      buf.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      buf.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      buf.push((0xF0 | (cp >> 18)).to_byte())
      buf.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      buf.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      buf.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  buf.push(b'\x00')
  Some(Bytes::from_array(buf[:]))
}

///|
fn require_ndk() -> Unit raise JniError {
  if jni_ndk_supported() == 0 {
    raise JniError::unavailable()
  }
}

///|
/// Obtain the native `AAssetManager*` pointer (as `UInt64`) for a Java `AssetManager`.
/// The caller must keep `asset_manager` alive while using the returned pointer.
pub fn asset_manager_from_java(
  asset_manager : JObject,
) -> UInt64 raise JniError {
  require_ndk()
  defer keepalive(asset_manager)
  let ptr = jni_ndk_asset_manager_from_java(asset_manager)
  if ptr == 0UL {
    check_jni()
    raise Missing
  }
  ptr
}

///|
/// Open an uncompressed asset file descriptor via `AAssetManager_open` +
/// `AAsset_openFileDescriptor64`, returning `(fd, start_offset, length)`.
/// Closes the `AAsset` handle immediately; caller owns `fd`.
pub fn asset_open_fd(
  asset_manager : JObject,
  path : String,
) -> (Int32, Int64, Int64) raise JniError {
  require_ndk()
  defer keepalive(asset_manager)
  let c_path = match ndk_c_utf8(path) {
    Some(b) => b
    None => raise Missing
  }
  let meta : FixedArray[Int64] = FixedArray::make(2, 0L)
  let fd = jni_ndk_asset_open_fd(asset_manager, c_path, meta)
  if fd < 0 {
    check_jni()
    raise Missing
  }
  (fd, meta[0], meta[1])
}

///|
/// Read an asset's contents into a MoonBit `Bytes` via `AAsset_getBuffer` +
/// `AAsset_getLength64`, closing the `AAsset` before returning.
pub fn asset_read_bytes(
  asset_manager : JObject,
  path : String,
) -> Bytes raise JniError {
  require_ndk()
  defer keepalive(asset_manager)
  let c_path = match ndk_c_utf8(path) {
    Some(b) => b
    None => raise Missing
  }
  let ok : FixedArray[Int32] = FixedArray::make(1, 0)
  let bytes = jni_ndk_asset_read_bytes(asset_manager, c_path, ok)
  if ok[0] == 0 {
    check_jni()
    raise Missing
  }
  bytes
}

///|
/// Acquire an `ANativeWindow*` pointer (as `UInt64`) from a Java `android.view.Surface`.
/// Release with `native_window_release` when finished.
pub fn native_window_from_surface(surface : JObject) -> UInt64 raise JniError {
  require_ndk()
  defer keepalive(surface)
  let ptr = jni_ndk_native_window_from_surface(surface)
  if ptr == 0UL {
    check_jni()
    raise Missing
  }
  ptr
}

///|
/// `ANativeWindow_getWidth`. Returns a negative value when `window_ptr == 0UL` or on host.
pub fn native_window_width(window_ptr : UInt64) -> Int32 {
  jni_ndk_native_window_width(window_ptr)
}

///|
/// `ANativeWindow_getHeight`. Returns a negative value when `window_ptr == 0UL` or on host.
pub fn native_window_height(window_ptr : UInt64) -> Int32 {
  jni_ndk_native_window_height(window_ptr)
}

///|
/// `ANativeWindow_getFormat`. Returns a negative value when `window_ptr == 0UL` or on host.
pub fn native_window_format(window_ptr : UInt64) -> Int32 {
  jni_ndk_native_window_format(window_ptr)
}

///|
/// `ANativeWindow_setBuffersGeometry`. Returns `0` on success, or negative on error / host.
pub fn native_window_set_buffers_geometry(
  window_ptr : UInt64,
  width : Int32,
  height : Int32,
  format : Int32,
) -> Int32 {
  jni_ndk_native_window_set_buffers_geometry(window_ptr, width, height, format)
}

///|
/// `ANativeWindow_release`. Safe no-op when `window_ptr == 0UL`.
pub fn native_window_release(window_ptr : UInt64) -> Unit {
  jni_ndk_native_window_release(window_ptr)
}

///|
/// GC-managed wrapper over an Android NDK `ANativeWindow*`.
/// Releases the native window automatically on GC (via background async dispose)
/// or eagerly via `close()`.
pub struct NativeWindow {
  priv raw : NativeWindowHandle
}

///|
/// Acquire a GC-managed `NativeWindow` from a Java `android.view.Surface`.
pub fn NativeWindow::from_surface(
  surface : JObject,
) -> NativeWindow raise JniError {
  require_ndk()
  defer keepalive(surface)
  let raw = jni_ndk_nw_from_surface(surface)
  if jni_ndk_nw_is_closed(raw) != 0 {
    check_jni()
    raise Missing
  }
  { raw, }
}

///|
/// `ANativeWindow_getWidth`. Returns a negative value when closed or on host.
pub fn NativeWindow::width(self : NativeWindow) -> Int32 {
  jni_ndk_nw_width(self.raw)
}

///|
/// `ANativeWindow_getHeight`. Returns a negative value when closed or on host.
pub fn NativeWindow::height(self : NativeWindow) -> Int32 {
  jni_ndk_nw_height(self.raw)
}

///|
/// `ANativeWindow_getFormat`. Returns a negative value when closed or on host.
pub fn NativeWindow::format(self : NativeWindow) -> Int32 {
  jni_ndk_nw_format(self.raw)
}

///|
/// `ANativeWindow_setBuffersGeometry`. Returns `0` on success, negative on error.
pub fn NativeWindow::set_buffers_geometry(
  self : NativeWindow,
  width : Int32,
  height : Int32,
  format : Int32,
) -> Int32 {
  jni_ndk_nw_set_buffers_geometry(self.raw, width, height, format)
}

///|
/// Lock, copy tightly-packed or strided RGBA_8888 bytes, and post to the surface.
pub fn NativeWindow::present_rgba(
  self : NativeWindow,
  rgba : BytesView,
  width : Int32,
  height : Int32,
  stride_bytes? : Int32,
) -> Unit raise JniError {
  require_ndk()
  if self.is_closed() || width <= 0 || height <= 0 {
    raise Missing
  }
  let stride = match stride_bytes {
    Some(s) => s
    None => width * 4
  }
  if jni_ndk_nw_present_rgba(
      self.raw,
      rgba.data(),
      rgba.start_offset(),
      rgba.length(),
      width,
      height,
      stride,
    ) !=
    0 {
    raise Missing
  }
}

///|
/// Raw `ANativeWindow*` address (`0UL` when closed) for interop (e.g. Vulkan/MediaCodec).
pub fn NativeWindow::raw_ptr(self : NativeWindow) -> UInt64 {
  jni_ndk_nw_raw_ptr(self.raw)
}

///|
/// Release the underlying `ANativeWindow*` immediately (idempotent).
pub fn NativeWindow::close(self : NativeWindow) -> Unit {
  jni_ndk_nw_close(self.raw)
}

///|
/// True once `close()` has run or the underlying pointer is null.
pub fn NativeWindow::is_closed(self : NativeWindow) -> Bool {
  jni_ndk_nw_is_closed(self.raw) != 0
}

// ---------------------------------------------------------------------------
// 1. AChoreographer VSync
// ---------------------------------------------------------------------------

///|
/// Post a one-shot `AChoreographer` VSync frame callback on the current Looper
/// thread. Receives the `CLOCK_MONOTONIC` frame timestamp in nanoseconds.
/// Raises `JniError::unavailable()` on non-Android hosts or `Missing` when the
/// calling thread has no `ALooper`.
pub fn post_vsync_frame(on_frame : (Int64) -> Unit) -> Unit raise JniError {
  require_ndk()
  let box : VSyncBox = { handler: on_frame, }
  if jni_ndk_post_vsync(fn(b, ts) { (b.handler)(ts) }, box) != 0 {
    raise Missing
  }
}

///|
/// Subscribe to continuous `AChoreographer` VSync frames on the current Looper
/// thread. Reposts automatically while the `Subscription` is active and
/// `on_frame(frame_time_ns)` returns `true`.
pub fn on_vsync_frames(
  on_frame : (Int64) -> Bool,
) -> Subscription raise JniError {
  require_ndk()
  let active = @ref.Ref(true)
  fn schedule_next() -> Unit raise JniError {
    post_vsync_frame(fn(frame_ns) {
      if !active.val {
        return
      }
      let keep = on_frame(frame_ns)
      if keep && active.val {
        schedule_next() catch {
          _ => active.val = false
        }
      } else {
        active.val = false
      }
    })
  }
  schedule_next()
  Subscription::with_active(fn() { active.val = false }, fn() { active.val })
}

///|
/// Suspend the current `@async` coroutine until the next `AChoreographer` VSync
/// tick on Android's main Looper, returning the `CLOCK_MONOTONIC` frame
/// timestamp in nanoseconds.
pub async fn await_vsync_frame() -> Int64 {
  require_ndk()
  let box = CallBox::new()
  let ts_slot : @ref.Ref[Int64?] = @ref.Ref(None)
  let err_slot : @ref.Ref[JniError?] = @ref.Ref(None)
  let cancelled = @ref.Ref(false)
  errdefer {
    cancelled.val = true
  }
  dispatch_main(fn() {
    if cancelled.val {
      box.complete()
      jni_async_wake()
      return
    }
    post_vsync_frame(fn(frame_ns) {
      if !cancelled.val {
        ts_slot.val = Some(frame_ns)
      }
      box.complete()
      jni_async_wake()
    }) catch {
      e => {
        err_slot.val = Some(e)
        box.complete()
        jni_async_wake()
      }
    }
  })
  box.wait()
  match err_slot.val {
    Some(e) => raise e
    None =>
      match ts_slot.val {
        Some(ts) => ts
        None => raise JniError::cancelled()
      }
  }
}

// ---------------------------------------------------------------------------
// 2. AndroidBitmap & ANativeWindow CPU Presenter
// ---------------------------------------------------------------------------

///|
/// Metadata returned by `AndroidBitmap_getInfo` (`libjnigraphics.so`).
pub(all) struct BitmapInfo {
  width : Int32
  height : Int32
  stride : Int32
  format : Int32
  flags : Int32
}

///|
pub impl Eq for BitmapInfo with fn equal(self, other) {
  self.width == other.width &&
  self.height == other.height &&
  self.stride == other.stride &&
  self.format == other.format &&
  self.flags == other.flags
}

///|
pub extend BitmapInfo with Eq::{equal, not_equal}

///|
pub impl Show for BitmapInfo with fn output(self, logger) {
  logger.write_string(
    "BitmapInfo(width=\{self.width}, height=\{self.height}, stride=\{self.stride}, format=\{self.format}, flags=\{self.flags})",
  )
}

///|
pub extend BitmapInfo with Show::{output, to_string}

///|
pub impl Debug for BitmapInfo with fn to_repr(self) {
  Repr::opaque_("BitmapInfo", Repr::literal(self.to_string()))
}

///|
pub extend BitmapInfo with Debug::{to_repr}

///|
fn bitmap_info_from_array(raw : FixedArray[Int32]) -> BitmapInfo {
  {
    width: raw[0],
    height: raw[1],
    stride: raw[2],
    format: raw[3],
    flags: raw[4],
  }
}

///|
fn check_bitmap_rc(rc : Int32) -> Unit raise JniError {
  if rc == -3 {
    raise JniError::unavailable()
  }
  if rc != 0 {
    check_jni()
    raise Missing
  }
}

///|
/// Query width, height, row stride (bytes), pixel format, and flags of an
/// `android.graphics.Bitmap` via dynamically loaded `libjnigraphics.so`.
pub fn bitmap_info(bitmap : JObject) -> BitmapInfo raise JniError {
  require_ndk()
  defer keepalive(bitmap)
  let raw : FixedArray[Int32] = FixedArray::make(5, 0)
  let rc = jni_ndk_bitmap_info(bitmap, raw)
  check_bitmap_rc(rc)
  bitmap_info_from_array(raw)
}

///|
/// Lock an `android.graphics.Bitmap`'s native pixel memory and copy all
/// `stride * height` bytes into `dst[dst_offset..]`.
pub fn bitmap_read_pixels(
  bitmap : JObject,
  dst : FixedArray[Byte],
  dst_offset~ : Int32 = 0,
) -> BitmapInfo raise JniError {
  require_ndk()
  defer keepalive(bitmap)
  if dst_offset < 0 || dst_offset > dst.length() {
    raise Missing
  }
  let raw : FixedArray[Int32] = FixedArray::make(5, 0)
  let rc = jni_ndk_bitmap_read_pixels(bitmap, dst, dst_offset, raw)
  check_bitmap_rc(rc)
  bitmap_info_from_array(raw)
}

///|
/// Lock an `android.graphics.Bitmap`'s native pixel memory and overwrite all
/// `stride * height` bytes from `src` (zero-copy `BytesView` slice).
pub fn bitmap_write_pixels(
  bitmap : JObject,
  src : BytesView,
) -> BitmapInfo raise JniError {
  require_ndk()
  defer keepalive(bitmap)
  let raw : FixedArray[Int32] = FixedArray::make(5, 0)
  let rc = jni_ndk_bitmap_write_pixels(
    bitmap,
    src.data(),
    src.start_offset(),
    src.length(),
    raw,
  )
  check_bitmap_rc(rc)
  bitmap_info_from_array(raw)
}

///|
/// Lock an `android.graphics.Bitmap` and `memcpy` its pixels directly into a
/// `DirectBuffer` without touching the MoonBit heap.
pub fn bitmap_blit_to_direct_buffer(
  bitmap : JObject,
  dst : DirectBuffer,
) -> BitmapInfo raise JniError {
  require_ndk()
  defer keepalive(bitmap)
  let dst_obj = dst.as_jobject()
  defer keepalive(dst_obj)
  let raw : FixedArray[Int32] = FixedArray::make(5, 0)
  let rc = jni_ndk_bitmap_blit_direct(bitmap, dst_obj, raw)
  check_bitmap_rc(rc)
  bitmap_info_from_array(raw)
}

///|
/// Present an RGBA8888 CPU pixel buffer onto an `ANativeWindow*` via
/// `ANativeWindow_lock` -> stride-aware row `memcpy` -> `ANativeWindow_unlockAndPost`.
pub fn native_window_present_rgba(
  window_ptr : UInt64,
  pixels : BytesView,
  width : Int32,
  height : Int32,
  src_stride_bytes? : Int32,
) -> Unit raise JniError {
  require_ndk()
  if window_ptr == 0UL || width <= 0 || height <= 0 {
    raise Missing
  }
  let row_bytes = width.to_int64() * 4L
  let stride = match src_stride_bytes {
    Some(s) => s
    None => width * 4
  }
  if stride.to_int64() < row_bytes {
    raise Missing
  }
  let needed = (height - 1).to_int64() * stride.to_int64() + row_bytes
  if needed > pixels.length().to_int64() {
    raise Missing
  }
  if jni_ndk_native_window_present_rgba(
      window_ptr,
      pixels.data(),
      pixels.start_offset(),
      pixels.length(),
      width,
      height,
      stride,
    ) !=
    0 {
    raise Missing
  }
}

// ---------------------------------------------------------------------------
// 3. AHardwareBuffer (API 26+)
// ---------------------------------------------------------------------------

///|
/// Description of an Android `AHardwareBuffer` (`AHardwareBuffer_Desc`).
pub(all) struct HardwareBufferDesc {
  width : Int32
  height : Int32
  layers : Int32
  format : Int32
  usage : UInt64
  stride : Int32
}

///|
pub impl Eq for HardwareBufferDesc with fn equal(self, other) {
  self.width == other.width &&
  self.height == other.height &&
  self.layers == other.layers &&
  self.format == other.format &&
  self.usage == other.usage &&
  self.stride == other.stride
}

///|
pub extend HardwareBufferDesc with Eq::{equal, not_equal}

///|
pub impl Show for HardwareBufferDesc with fn output(self, logger) {
  logger.write_string(
    "HardwareBufferDesc(width=\{self.width}, height=\{self.height}, layers=\{self.layers}, format=\{self.format}, usage=\{self.usage}, stride=\{self.stride})",
  )
}

///|
pub extend HardwareBufferDesc with Show::{output, to_string}

///|
pub impl Debug for HardwareBufferDesc with fn to_repr(self) {
  Repr::opaque_("HardwareBufferDesc", Repr::literal(self.to_string()))
}

///|
pub extend HardwareBufferDesc with Debug::{to_repr}

///|
/// Reference-counted wrapper over an Android NDK `AHardwareBuffer*` (API 26+).
/// Calls `AHardwareBuffer_release` on `close()` or garbage collection.
pub struct HardwareBuffer {
  priv raw : HardwareBufferHandle
}

///|
/// Allocate a new native `AHardwareBuffer` with the given dimensions, pixel
/// format (`AHARDWAREBUFFER_FORMAT_*`), usage mask (`AHARDWAREBUFFER_USAGE_*`),
/// and layer count.
pub fn HardwareBuffer::alloc(
  width : Int32,
  height : Int32,
  format : Int32,
  usage : UInt64,
  layers~ : Int32 = 1,
) -> HardwareBuffer raise JniError {
  require_ndk()
  if width <= 0 || height <= 0 || layers <= 0 || format <= 0 {
    raise Missing
  }
  let raw = jni_ndk_hwbuf_alloc(width, height, layers, format, usage)
  if jni_ndk_hwbuf_is_closed(raw) != 0 {
    raise Missing
  }
  { raw, }
}

///|
/// Adopt a Java `android.hardware.HardwareBuffer` into an owned native
/// `HardwareBuffer` (`AHardwareBuffer_fromHardwareBuffer` + `acquire`).
pub fn HardwareBuffer::from_java(
  hb_obj : JObject,
) -> HardwareBuffer raise JniError {
  require_ndk()
  defer keepalive(hb_obj)
  let raw = jni_ndk_hwbuf_from_java(hb_obj)
  if jni_ndk_hwbuf_is_closed(raw) != 0 {
    check_jni()
    raise Missing
  }
  { raw, }
}

///|
/// Wrap this native `AHardwareBuffer` in a new Java
/// `android.hardware.HardwareBuffer` (`AHardwareBuffer_toHardwareBuffer`).
pub fn HardwareBuffer::to_java(self : HardwareBuffer) -> JObject raise JniError {
  require_ndk()
  if self.is_closed() {
    raise Missing
  }
  match adopt_object(jni_ndk_hwbuf_to_java(self.raw)) {
    Some(obj) => obj
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Return the `AHardwareBuffer_Desc` metadata for this buffer, or a zeroed
/// `HardwareBufferDesc` if the handle is closed.
pub fn HardwareBuffer::describe(self : HardwareBuffer) -> HardwareBufferDesc {
  let out_i32 : FixedArray[Int32] = FixedArray::make(5, 0)
  let out_u64 : FixedArray[UInt64] = FixedArray::make(1, 0UL)
  if jni_ndk_hwbuf_describe(self.raw, out_i32, out_u64) != 0 {
    return { width: 0, height: 0, layers: 0, format: 0, usage: 0UL, stride: 0, }
  }
  {
    width: out_i32[0],
    height: out_i32[1],
    layers: out_i32[2],
    format: out_i32[3],
    usage: out_u64[0],
    stride: out_i32[4],
  }
}

///|
/// Underlying `AHardwareBuffer*` address (as `UInt64`), or `0UL` when closed.
pub fn HardwareBuffer::raw_ptr(self : HardwareBuffer) -> UInt64 {
  jni_ndk_hwbuf_raw_ptr(self.raw)
}

///|
/// Lock this `AHardwareBuffer` for CPU reading and copy its tightly packed
/// bytes into `dst[dst_offset..]`. Returns the number of bytes read.
pub fn HardwareBuffer::read_bytes(
  self : HardwareBuffer,
  dst : FixedArray[Byte],
  dst_offset~ : Int32 = 0,
) -> Int32 raise JniError {
  require_ndk()
  if self.is_closed() || dst_offset < 0 || dst_offset > dst.length() {
    raise Missing
  }
  let n = jni_ndk_hwbuf_read_bytes(self.raw, dst, dst_offset)
  if n < 0 {
    raise Missing
  }
  n
}

///|
/// Lock this `AHardwareBuffer` for CPU writing and copy bytes from `src`
/// (zero-copy `BytesView`) into the buffer. Returns the number of bytes written.
pub fn HardwareBuffer::write_bytes(
  self : HardwareBuffer,
  src : BytesView,
) -> Int32 raise JniError {
  require_ndk()
  if self.is_closed() {
    raise Missing
  }
  let n = jni_ndk_hwbuf_write_bytes(
    self.raw,
    src.data(),
    src.start_offset(),
    src.length(),
  )
  if n < 0 {
    raise Missing
  }
  n
}

///|
/// Release the underlying `AHardwareBuffer` immediately (idempotent).
pub fn HardwareBuffer::close(self : HardwareBuffer) -> Unit {
  jni_ndk_hwbuf_close(self.raw)
}

///|
/// True once `close()` has run or the underlying pointer is null.
pub fn HardwareBuffer::is_closed(self : HardwareBuffer) -> Bool {
  jni_ndk_hwbuf_is_closed(self.raw) != 0
}

// ---------------------------------------------------------------------------
// 4. ASensorManager & ALooper
// ---------------------------------------------------------------------------

///|
/// Android NDK `ASENSOR_TYPE_ACCELEROMETER` (`1`).
pub const SENSOR_TYPE_ACCELEROMETER : Int32 = 1

///|
/// Android NDK `ASENSOR_TYPE_MAGNETIC_FIELD` (`2`).
pub const SENSOR_TYPE_MAGNETIC_FIELD : Int32 = 2

///|
/// Android NDK `ASENSOR_TYPE_GYROSCOPE` (`4`).
pub const SENSOR_TYPE_GYROSCOPE : Int32 = 4

///|
/// Android NDK `ASENSOR_TYPE_LIGHT` (`5`).
pub const SENSOR_TYPE_LIGHT : Int32 = 5

///|
/// Android NDK `ASENSOR_TYPE_PROXIMITY` (`8`).
pub const SENSOR_TYPE_PROXIMITY : Int32 = 8

///|
/// Android NDK `ASENSOR_TYPE_STEP_COUNTER` (`19`).
pub const SENSOR_TYPE_STEP_COUNTER : Int32 = 19

///|
/// Android NDK `ASENSOR_TYPE_HEART_RATE` (`21`).
pub const SENSOR_TYPE_HEART_RATE : Int32 = 21

///|
/// One decoded sample from an NDK `ASensorEventQueue`.
pub(all) struct SensorEventSample {
  sensor_type : Int32
  timestamp_ns : Int64
  accuracy : Int32
  x : Float
  y : Float
  z : Float
  w : Float
}

///|
pub impl Eq for SensorEventSample with fn equal(self, other) {
  self.sensor_type == other.sensor_type &&
  self.timestamp_ns == other.timestamp_ns &&
  self.accuracy == other.accuracy &&
  self.x == other.x &&
  self.y == other.y &&
  self.z == other.z &&
  self.w == other.w
}

///|
pub extend SensorEventSample with Eq::{equal, not_equal}

///|
pub impl Show for SensorEventSample with fn output(self, logger) {
  logger.write_string(
    "SensorEventSample(type=\{self.sensor_type}, ts=\{self.timestamp_ns}, acc=\{self.accuracy}, x=\{self.x}, y=\{self.y}, z=\{self.z}, w=\{self.w})",
  )
}

///|
pub extend SensorEventSample with Show::{output, to_string}

///|
pub impl Debug for SensorEventSample with fn to_repr(self) {
  Repr::opaque_("SensorEventSample", Repr::literal(self.to_string()))
}

///|
pub extend SensorEventSample with Debug::{to_repr}

///|
/// Return `true` if the device exposes a default sensor for `sensor_type`
/// (`ASensorManager_getDefaultSensor`). Returns `false` on non-Android hosts.
pub fn sensor_available(sensor_type : Int32) -> Bool {
  jni_ndk_sensor_available(sensor_type) != 0
}

///|
/// Reference-counted wrapper over an enabled Android NDK `ASensorEventQueue`.
/// Disables the sensor and destroys the event queue on `close()` or GC.
pub struct SensorStream {
  priv raw : SensorStreamHandle
}

///|
/// Open and enable the default sensor of `sensor_type` with an optional
/// sampling period in microseconds (default `20000` us = 50 Hz).
pub fn SensorStream::open(
  sensor_type : Int32,
  sampling_period_us~ : Int32 = 20000,
) -> SensorStream raise JniError {
  require_ndk()
  let raw = jni_ndk_sensor_open(sensor_type, sampling_period_us)
  if jni_ndk_sensor_is_closed(raw) != 0 {
    raise Missing
  }
  { raw, }
}

///|
/// Non-blocking drain of up to `max_events` pending sensor samples from the
/// underlying `ASensorEventQueue`. Returns an empty array if closed or no
/// events are queued.
pub fn SensorStream::poll_events(
  self : SensorStream,
  max_events~ : Int32 = 16,
) -> Array[SensorEventSample] {
  if self.is_closed() || max_events <= 0 {
    return []
  }
  let out_meta : FixedArray[Int32] = FixedArray::make(max_events * 2, 0)
  let out_ts : FixedArray[Int64] = FixedArray::make(max_events, 0L)
  let out_vals : FixedArray[Float] = FixedArray::make(max_events * 4, 0.0)
  let count = jni_ndk_sensor_poll(
    self.raw,
    max_events,
    out_meta,
    out_ts,
    out_vals,
  )
  if count <= 0 {
    return []
  }
  let out : Array[SensorEventSample] = Array(capacity=count)
  for i = 0; i < count; i = i + 1 {
    out.push({
      sensor_type: out_meta[i * 2],
      timestamp_ns: out_ts[i],
      accuracy: out_meta[i * 2 + 1],
      x: out_vals[i * 4 + 0],
      y: out_vals[i * 4 + 1],
      z: out_vals[i * 4 + 2],
      w: out_vals[i * 4 + 3],
    })
  }
  out
}

///|
/// Disable the sensor and destroy its `ASensorEventQueue` (idempotent).
pub fn SensorStream::close(self : SensorStream) -> Unit {
  jni_ndk_sensor_close(self.raw)
}

///|
/// True once `close()` has run or the stream is inactive.
pub fn SensorStream::is_closed(self : SensorStream) -> Bool {
  jni_ndk_sensor_is_closed(self.raw) != 0
}

///|
/// Subscribe to event-driven `ASensorEventQueue` batches on the current thread's
/// `ALooper` (`ALOOPER_POLL_CALLBACK`), sleeping at 0% CPU between kernel sensor
/// wakeups. `on_events` receives each drained non-empty batch and returns `true`
/// to stay subscribed or `false` to stop.
///
/// Raises `JniError::unavailable()` on non-Android hosts or `Missing` when the
/// requested sensor is absent.
pub fn SensorStream::subscribe(
  sensor_type : Int32,
  on_events : (Array[SensorEventSample]) -> Bool,
  sampling_period_us~ : Int32 = 20000,
) -> Subscription raise JniError {
  require_ndk()
  // Store only a non-owning raw state pointer (UInt64) inside the ALooper
  // callback closure so there is no Perceus RC cycle (SensorStream -> st ->
  // box -> closure -> SensorStream). sensor_looper_cb retains st across the
  // callback invocation, and sensor_poll_raw uses atomic try_retain.
  let raw_state_slot : @ref.Ref[UInt64] = @ref.Ref(0UL)
  let box : LooperFdBox = {
    handler: fn(_fd, _ev) {
      let raw_st = raw_state_slot.val
      if raw_st == 0UL {
        return false
      }
      let max_events = 32
      let out_meta : FixedArray[Int32] = FixedArray::make(max_events * 2, 0)
      let out_ts : FixedArray[Int64] = FixedArray::make(max_events, 0L)
      let out_vals : FixedArray[Float] = FixedArray::make(max_events * 4, 0.0)
      let count = jni_ndk_sensor_poll_raw(
        raw_st, max_events, out_meta, out_ts, out_vals,
      )
      if count <= 0 {
        true
      } else {
        let batch : Array[SensorEventSample] = Array(capacity=count)
        for i = 0; i < count; i = i + 1 {
          batch.push({
            sensor_type: out_meta[i * 2],
            timestamp_ns: out_ts[i],
            accuracy: out_meta[i * 2 + 1],
            x: out_vals[i * 4 + 0],
            y: out_vals[i * 4 + 1],
            z: out_vals[i * 4 + 2],
            w: out_vals[i * 4 + 3],
          })
        }
        on_events(batch)
      }
    },
  }
  let raw = jni_ndk_sensor_open_cb(
    sensor_type,
    sampling_period_us,
    fn(b, fd, ev) { if (b.handler)(fd, ev) { 1 } else { 0 } },
    box,
  )
  if jni_ndk_sensor_is_closed(raw) != 0 {
    raise Missing
  }
  let stream : SensorStream = { raw, }
  raw_state_slot.val = jni_ndk_sensor_raw_state(raw)
  Subscription::with_active(
    fn() {
      raw_state_slot.val = 0UL
      stream.close()
    },
    fn() { !stream.is_closed() },
  )
}

///|
/// Bridge an event-driven NDK `ASensorEventQueue` into a bounded
/// `AsyncQueue[SensorEventSample]` (`discard_oldest` backpressure so stale
/// readings drop without stalling the `ALooper` thread). Cancelling the
/// returned `Subscription` disables the sensor and closes the queue.
pub fn SensorStream::to_queue(
  sensor_type : Int32,
  sampling_period_us~ : Int32 = 20000,
  capacity~ : Int32 = 64,
) -> (AsyncQueue[SensorEventSample], Subscription) raise JniError {
  let cap = if capacity > 0 { capacity } else { 64 }
  let q : AsyncQueue[SensorEventSample] = AsyncQueue::discard_oldest(cap)
  let sub = SensorStream::subscribe(
    sensor_type,
    fn(batch) {
      for sample in batch {
        ignore(q.try_put(sample) catch { _ => false })
      }
      true
    },
    sampling_period_us~,
  )
  let combined = Subscription::with_active(
    fn() {
      sub.cancel()
      q.close()
    },
    fn() { sub.is_active() },
  )
  (q, combined)
}

///|
/// `ALooper` event flag: file descriptor is readable (`ALOOPER_EVENT_INPUT`).
pub const ALOOPER_EVENT_INPUT : Int32 = 1

///|
/// `ALooper` event flag: file descriptor is writable (`ALOOPER_EVENT_OUTPUT`).
pub const ALOOPER_EVENT_OUTPUT : Int32 = 2

///|
/// `ALooper` event flag: error condition on fd (`ALOOPER_EVENT_ERROR`).
pub const ALOOPER_EVENT_ERROR : Int32 = 4

///|
/// `ALooper` event flag: peer closed fd (`ALOOPER_EVENT_HANGUP`).
pub const ALOOPER_EVENT_HANGUP : Int32 = 8

///|
/// Watch `fd` on the current thread's `ALooper` (`ALooper_forThread` +
/// `ALooper_addFd`). Invokes `cb(fd, triggered_events)` with the JNI GIL held;
/// returning `false` or cancelling the returned `Subscription` unregisters `fd`.
pub fn looper_watch_fd(
  fd : Int32,
  events : Int32,
  cb : (Int32, Int32) -> Bool,
) -> Subscription raise JniError {
  require_ndk()
  if fd < 0 {
    raise Missing
  }
  let box : LooperFdBox = { handler: cb, }
  let handle = jni_ndk_looper_watch_fd(
    fd,
    events,
    fn(b, f, ev) { if (b.handler)(f, ev) { 1 } else { 0 } },
    box,
  )
  if jni_ndk_looper_watch_is_active(handle) == 0 {
    raise Missing
  }
  Subscription::with_active(fn() { jni_ndk_looper_watch_close(handle) }, fn() {
    jni_ndk_looper_watch_is_active(handle) != 0
  })
}

// ---------------------------------------------------------------------------
// 5. ASharedMemory (API 26+)
// ---------------------------------------------------------------------------

///|
/// Create a named anonymous shared memory region (`ASharedMemory_create`) of
/// `size` bytes, returning its native file descriptor. Caller owns the fd.
pub fn shared_memory_create(
  name : String,
  size : Int32,
) -> Int32 raise JniError {
  require_ndk()
  if size <= 0 {
    raise Missing
  }
  let c_name = match ndk_c_utf8(name) {
    Some(b) => b
    None => raise Missing
  }
  let fd = jni_ndk_shared_memory_create(c_name, size)
  if fd < 0 {
    raise Missing
  }
  fd
}

///|
/// Query the size in bytes of an `ASharedMemory` file descriptor
/// (`ASharedMemory_getSize`). Returns `-1L` when `fd < 0` or on non-Android hosts.
pub fn shared_memory_size(fd : Int32) -> Int64 {
  jni_ndk_shared_memory_size(fd)
}

///|
/// Restrict memory protection flags on an `ASharedMemory` file descriptor
/// (`ASharedMemory_setProt`, e.g. `PROT_READ = 1`). Returns `false` on error or host.
pub fn shared_memory_set_prot(fd : Int32, prot : Int32) -> Bool {
  jni_ndk_shared_memory_set_prot(fd, prot) != 0
}

// ---------------------------------------------------------------------------
// 6. Batch MotionEvent & Wear OS Rotary Axis Reader
// ---------------------------------------------------------------------------

///|
/// Android `MotionEvent.AXIS_VSCROLL` (`9`): vertical wheel / touchpad scroll.
pub const MOTION_AXIS_VSCROLL : Int32 = 9

///|
/// Android `MotionEvent.AXIS_HSCROLL` (`10`): horizontal wheel / touchpad scroll.
pub const MOTION_AXIS_HSCROLL : Int32 = 10

///|
/// Android `MotionEvent.AXIS_SCROLL` (`26`): Wear OS Digital Crown / rotary bezel axis.
pub const MOTION_AXIS_SCROLL : Int32 = 26

///|
/// One pointer sample extracted from an Android `MotionEvent` batch read.
pub(all) struct MotionPointerSample {
  pointer_id : Int32
  x : Float
  y : Float
  pressure : Float
  size : Float
  tool_type : Int32
}

///|
pub impl Eq for MotionPointerSample with fn equal(self, other) {
  self.pointer_id == other.pointer_id &&
  self.x == other.x &&
  self.y == other.y &&
  self.pressure == other.pressure &&
  self.size == other.size &&
  self.tool_type == other.tool_type
}

///|
pub extend MotionPointerSample with Eq::{equal, not_equal}

///|
pub impl Show for MotionPointerSample with fn output(self, logger) {
  logger.write_string(
    "MotionPointerSample(id=\{self.pointer_id}, x=\{self.x}, y=\{self.y}, p=\{self.pressure}, sz=\{self.size}, tool=\{self.tool_type})",
  )
}

///|
pub extend MotionPointerSample with Show::{output, to_string}

///|
pub impl Debug for MotionPointerSample with fn to_repr(self) {
  Repr::opaque_("MotionPointerSample", Repr::literal(self.to_string()))
}

///|
pub extend MotionPointerSample with Debug::{to_repr}

///|
/// Snapshot of an Android `MotionEvent` (pointers, scroll/rotary axes, and
/// optional historical `(x, y)` pairs) read in a single native FFI crossing.
pub(all) struct MotionEventBatch {
  action_masked : Int32
  action_index : Int32
  event_time_ms : Int64
  button_state : Int32
  meta_state : Int32
  vscroll : Float
  hscroll : Float
  rotary_scroll : Float
  pointers : Array[MotionPointerSample]
  history_xy : Array[Float]
}

///|
pub impl Eq for MotionEventBatch with fn equal(self, other) {
  self.action_masked == other.action_masked &&
  self.action_index == other.action_index &&
  self.event_time_ms == other.event_time_ms &&
  self.button_state == other.button_state &&
  self.meta_state == other.meta_state &&
  self.vscroll == other.vscroll &&
  self.hscroll == other.hscroll &&
  self.rotary_scroll == other.rotary_scroll &&
  self.pointers == other.pointers &&
  self.history_xy == other.history_xy
}

///|
pub extend MotionEventBatch with Eq::{equal, not_equal}

///|
pub impl Show for MotionEventBatch with fn output(self, logger) {
  logger.write_string(
    "MotionEventBatch(action=\{self.action_masked}, idx=\{self.action_index}, t=\{self.event_time_ms}, rotary=\{self.rotary_scroll}, ptrs=\{self.pointers.length()}, hist=\{self.history_xy.length() / 2})",
  )
}

///|
pub extend MotionEventBatch with Show::{output, to_string}

///|
pub impl Debug for MotionEventBatch with fn to_repr(self) {
  Repr::opaque_("MotionEventBatch", Repr::literal(self.to_string()))
}

///|
pub extend MotionEventBatch with Debug::{to_repr}

///|
/// Read action metadata, scroll/Wear OS rotary axes, up to 16 active pointers,
/// and (when `include_history` is `true`) up to 32 historical `(x, y)` pairs
/// from an Android `MotionEvent` in one native FFI crossing.
/// Raises `JniError::unavailable()` on non-Android hosts.
pub fn motion_event_batch(
  event : JObject,
  include_history~ : Bool = false,
) -> MotionEventBatch raise JniError {
  require_ndk()
  defer keepalive(event)
  let max_ptrs = 16
  let max_hist_floats = if include_history { 64 } else { 2 }
  let out_hdr : FixedArray[Int32] = FixedArray::make(6, 0)
  let out_time : FixedArray[Int64] = FixedArray::make(1, 0L)
  let out_axes : FixedArray[Float] = FixedArray::make(3, 0.0)
  let out_ptr_meta : FixedArray[Int32] = FixedArray::make(max_ptrs * 2, 0)
  let out_ptr_vals : FixedArray[Float] = FixedArray::make(max_ptrs * 4, 0.0)
  let out_hist_xy : FixedArray[Float] = FixedArray::make(max_hist_floats, 0.0)
  let rc = jni_ndk_motion_event_read(
    event,
    if include_history {
      1
    } else {
      0
    },
    out_hdr,
    out_time,
    out_axes,
    max_ptrs,
    out_ptr_meta,
    out_ptr_vals,
    if include_history {
      max_hist_floats
    } else {
      0
    },
    out_hist_xy,
  )
  if rc != 0 {
    check_jni()
    raise Missing
  }
  let n_ptrs = out_hdr[2]
  let pointers : Array[MotionPointerSample] = Array(capacity=n_ptrs)
  for i = 0; i < n_ptrs; i = i + 1 {
    pointers.push({
      pointer_id: out_ptr_meta[i * 2],
      tool_type: out_ptr_meta[i * 2 + 1],
      x: out_ptr_vals[i * 4 + 0],
      y: out_ptr_vals[i * 4 + 1],
      pressure: out_ptr_vals[i * 4 + 2],
      size: out_ptr_vals[i * 4 + 3],
    })
  }
  let n_hist = out_hdr[3]
  let history_xy : Array[Float] = Array(capacity=n_hist)
  for i = 0; i < n_hist; i = i + 1 {
    history_xy.push(out_hist_xy[i])
  }
  {
    action_masked: out_hdr[0],
    action_index: out_hdr[1],
    event_time_ms: out_time[0],
    button_state: out_hdr[4],
    meta_state: out_hdr[5],
    vscroll: out_axes[0],
    hscroll: out_axes[1],
    rotary_scroll: out_axes[2],
    pointers,
    history_xy,
  }
}
