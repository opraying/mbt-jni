///|
/// - **Overlay**: builder-values

///|
fn rgba_expected_byte_len(width : Int, height : Int) -> Int? {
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
  width : Int,
  height : Int,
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
  let arr = match @JniRuntime.JByteArray::from_bytes(rgba) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  let buf = @JavaNio.ByteBuffer::wrap(arr)
  @JniRuntime.check_jni()
  bmp.copy_pixels_from_buffer(buf)
  @JniRuntime.check_jni()
  bmp
}

///|
/// Copy pixels from `self` into tightly packed RGBA8888 bytes (`width * height * 4`).
/// Converts non-`ARGB_8888` bitmaps via a temporary `ARGB_8888` copy.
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
  defer {
    if needs_copy {
      src.recycle()
    }
  }
  let arr = match @JniRuntime.JByteArray::make(byte_len) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  let buf = @JavaNio.ByteBuffer::wrap(arr)
  @JniRuntime.check_jni()
  src.copy_pixels_to_buffer(buf)
  @JniRuntime.check_jni()
  arr.to_bytes()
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
