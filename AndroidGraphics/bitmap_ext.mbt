///|
/// - **Overlay**: builder-values

///|
fn rgba_expected_byte_len(width : Int32, height : Int32) -> Int32? {
  if width <= 0 || height <= 0 {
    return None
  }
  let total = width.to_int64() * height.to_int64() * 4L
  if total <= 0L || total > 0x7FFF_FFFFL {
    None
  } else {
    Some(total.to_int())
  }
}

///|
/// Create an `ARGB_8888` `Bitmap` from tightly packed RGBA8888 bytes (`width * height * 4`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Bitmap::from_rgba_bytes(
  rgba : Bytes,
  width : Int32,
  height : Int32,
) -> Bitmap raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let expected = match rgba_expected_byte_len(width, height) {
    Some(n) => n
    None => raise @JniRuntime.Missing
  }
  if rgba.length() != expected {
    raise @JniRuntime.Missing
  }
  let bmp = Bitmap::create_bitmap_int_int_config(
    width,
    height,
    Bitmap_Config::get_argb_8888(),
  )
  @JniRuntime.check_jni()
  errdefer bmp.recycle()
  ignore(@JniRuntime.bitmap_write_pixels(bmp.as_jobject(), rgba[:]))
  bmp
}

///|
/// Copy pixels from `self` into tightly packed RGBA8888 bytes (`width * height * 4`).
/// Converts non-`ARGB_8888` bitmaps via a temporary `ARGB_8888` copy and reads
/// pixels directly through NDK `libjnigraphics.so` without Java heap copies.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Bitmap::to_rgba_bytes(self : Bitmap) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if self.is_recycled() {
    raise @JniRuntime.Missing
  }
  let w = self.width()
  let h = self.height()
  let byte_len = match rgba_expected_byte_len(w, h) {
    Some(n) => n
    None => raise @JniRuntime.Missing
  }
  let argb = Bitmap_Config::get_argb_8888()
  let needs_copy = match self.config() {
    Some(cfg) => cfg != argb
    None => true
  }
  let src = if needs_copy {
    match self.copy(argb, false) {
      Some(c) => c
      None => {
        @JniRuntime.check_jni()
        raise @JniRuntime.Missing
      }
    }
  } else {
    self
  }
  defer (if needs_copy { src.recycle() })
  let row_bytes = w * 4
  let info = @JniRuntime.bitmap_info(src.as_jobject())
  if info.stride == row_bytes {
    let dst = FixedArray::make(byte_len, b'\x00')
    ignore(@JniRuntime.bitmap_read_pixels(src.as_jobject(), dst))
    Bytes::from_array(dst[:])
  } else {
    let total_stride = info.stride.to_int64() * h.to_int64()
    if info.stride < row_bytes ||
      total_stride <= 0L ||
      total_stride > 0x7FFF_FFFFL {
      raise @JniRuntime.Missing
    }
    let raw = FixedArray::make(total_stride.to_int(), b'\x00')
    ignore(@JniRuntime.bitmap_read_pixels(src.as_jobject(), raw))
    let dst = FixedArray::make(byte_len, b'\x00')
    for y = 0; y < h; y = y + 1 {
      let src_base = y * info.stride
      let dst_base = y * row_bytes
      for x = 0; x < row_bytes; x = x + 1 {
        dst[dst_base + x] = raw[src_base + x]
      }
    }
    Bytes::from_array(dst[:])
  }
}

///|
/// Decode compressed image bytes (PNG, JPEG, WebP, etc.) into an immutable
/// `Bitmap` via `BitmapFactory.decodeByteArray`. Returns `None` if `bytes` is
/// empty or cannot be decoded.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Bitmap::from_encoded_bytes(
  bytes : Bytes,
) -> Bitmap? raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if bytes.length() == 0 {
    return None
  }
  let arr = match @JniRuntime.JByteArray::from_bytes(bytes) {
    Some(a) => a
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let bmp = BitmapFactory::decode_byte_array(arr, 0, bytes.length())
  @JniRuntime.check_jni()
  bmp
}
