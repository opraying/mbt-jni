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
  let ptr = jni_ndk_asset_manager_from_java(asset_manager)
  keepalive(asset_manager)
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
  let c_path = match ndk_c_utf8(path) {
    Some(b) => b
    None => raise Missing
  }
  let meta : FixedArray[Int64] = FixedArray::make(2, 0L)
  let fd = jni_ndk_asset_open_fd(asset_manager, c_path, meta)
  keepalive(asset_manager)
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
  let c_path = match ndk_c_utf8(path) {
    Some(b) => b
    None => raise Missing
  }
  let ok : FixedArray[Int32] = FixedArray::make(1, 0)
  let bytes = jni_ndk_asset_read_bytes(asset_manager, c_path, ok)
  keepalive(asset_manager)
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
  let ptr = jni_ndk_native_window_from_surface(surface)
  keepalive(surface)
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
