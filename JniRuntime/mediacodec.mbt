///|
/// Android NDK hardware video/audio codec wrapper (`libmediandk.so` `AMediaCodec`,
/// dynamically loaded via `dlopen` on API 26+).

///|
priv type MediaCodecHandle

///|
extern "C" fn jni_mediacodec_supported() -> Int32 = "jni_mediacodec_supported"

///|
#borrow(mime)
extern "C" fn jni_mediacodec_create(
  mime : Bytes,
  is_encoder : Int32,
) -> MediaCodecHandle = "jni_mediacodec_create"

///|
#borrow(handle, mime)
extern "C" fn jni_mediacodec_configure_video(
  handle : MediaCodecHandle,
  mime : Bytes,
  width : Int32,
  height : Int32,
  surface_window_ptr : UInt64,
  bitrate : Int32,
  frame_rate : Int32,
  i_frame_interval : Int32,
  color_format : Int32,
  is_encoder : Int32,
) -> Int32 = "jni_mediacodec_configure_video"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_start(handle : MediaCodecHandle) -> Int32 = "jni_mediacodec_start"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_stop(handle : MediaCodecHandle) -> Int32 = "jni_mediacodec_stop"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_flush(handle : MediaCodecHandle) -> Int32 = "jni_mediacodec_flush"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_close(handle : MediaCodecHandle) -> Unit = "jni_mediacodec_close"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_is_closed(handle : MediaCodecHandle) -> Int32 = "jni_mediacodec_is_closed"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_dequeue_input(
  handle : MediaCodecHandle,
  timeout_us : Int64,
) -> Int32 = "jni_mediacodec_dequeue_input"

///|
#borrow(handle, src)
extern "C" fn jni_mediacodec_queue_input(
  handle : MediaCodecHandle,
  index : Int32,
  src : Bytes,
  src_offset : Int32,
  src_len : Int32,
  pts_us : Int64,
  flags : Int32,
) -> Int32 = "jni_mediacodec_queue_input"

///|
#borrow(handle, out_info, out_pts)
extern "C" fn jni_mediacodec_dequeue_output(
  handle : MediaCodecHandle,
  timeout_us : Int64,
  out_info : FixedArray[Int32],
  out_pts : FixedArray[Int64],
) -> Int32 = "jni_mediacodec_dequeue_output"

///|
#borrow(handle, dst)
extern "C" fn jni_mediacodec_read_output(
  handle : MediaCodecHandle,
  index : Int32,
  dst : FixedArray[Byte],
  dst_offset : Int32,
  max_len : Int32,
) -> Int32 = "jni_mediacodec_read_output"

///|
#borrow(handle)
extern "C" fn jni_mediacodec_release_output(
  handle : MediaCodecHandle,
  index : Int32,
  render : Int32,
) -> Int32 = "jni_mediacodec_release_output"

///|
#borrow(handle, out_fmt)
extern "C" fn jni_mediacodec_output_format(
  handle : MediaCodecHandle,
  out_fmt : FixedArray[Int32],
) -> Int32 = "jni_mediacodec_output_format"

///|
/// Return `true` when Android NDK `libmediandk.so` (`AMediaCodec`) is available.
pub fn mediacodec_supported() -> Bool {
  jni_mediacodec_supported() != 0
}

///|
/// Negotiated output video format reported by `AMediaCodec_getOutputFormat`.
pub(all) struct VideoFormatInfo {
  width : Int32
  height : Int32
  stride : Int32
  slice_height : Int32
  color_format : Int32
}

///|
pub impl Eq for VideoFormatInfo with fn equal(self, other) {
  self.width == other.width &&
  self.height == other.height &&
  self.stride == other.stride &&
  self.slice_height == other.slice_height &&
  self.color_format == other.color_format
}

///|
pub extend VideoFormatInfo with Eq::{equal, not_equal}

///|
pub impl Show for VideoFormatInfo with fn output(self, logger) {
  logger.write_string(
    "VideoFormatInfo(width=\{self.width}, height=\{self.height}, stride=\{self.stride}, slice_height=\{self.slice_height}, color_format=\{self.color_format})",
  )
}

///|
pub extend VideoFormatInfo with Show::{output, to_string}

///|
pub impl Debug for VideoFormatInfo with fn to_repr(self) {
  Repr::opaque_("VideoFormatInfo", Repr::literal(self.to_string()))
}

///|
pub extend VideoFormatInfo with Debug::{to_repr}

///|
/// Result of `NativeMediaCodec::dequeue_output_buffer`.
pub(all) enum CodecOutput {
  Buffer(
    index~ : Int32,
    offset~ : Int32,
    size~ : Int32,
    presentation_time_us~ : Int64,
    flags~ : Int32,
  )
  TryAgainLater
  FormatChanged
  BuffersChanged
}

///|
pub impl Eq for CodecOutput with fn equal(self, other) {
  match (self, other) {
    (
      Buffer(index=i1, offset=o1, size=s1, presentation_time_us=p1, flags=f1),
      Buffer(index=i2, offset=o2, size=s2, presentation_time_us=p2, flags=f2),
    ) => i1 == i2 && o1 == o2 && s1 == s2 && p1 == p2 && f1 == f2
    (TryAgainLater, TryAgainLater) => true
    (FormatChanged, FormatChanged) => true
    (BuffersChanged, BuffersChanged) => true
    _ => false
  }
}

///|
pub extend CodecOutput with Eq::{equal, not_equal}

///|
pub impl Show for CodecOutput with fn output(self, logger) {
  match self {
    Buffer(index~, offset~, size~, presentation_time_us~, flags~) =>
      logger.write_string(
        "CodecOutput::Buffer(index=\{index}, offset=\{offset}, size=\{size}, pts=\{presentation_time_us}, flags=\{flags})",
      )
    TryAgainLater => logger.write_string("CodecOutput::TryAgainLater")
    FormatChanged => logger.write_string("CodecOutput::FormatChanged")
    BuffersChanged => logger.write_string("CodecOutput::BuffersChanged")
  }
}

///|
pub extend CodecOutput with Show::{output, to_string}

///|
pub impl Debug for CodecOutput with fn to_repr(self) {
  Repr::opaque_("CodecOutput", Repr::literal(self.to_string()))
}

///|
pub extend CodecOutput with Debug::{to_repr}

///|
/// Reference-counted wrapper over an Android NDK `AMediaCodec*`.
/// Stops and deletes the native codec on `close()` or GC.
pub struct NativeMediaCodec {
  priv raw : MediaCodecHandle
}

///|
fn require_mediacodec() -> Unit raise JniError {
  if !mediacodec_supported() {
    raise JniError::unavailable()
  }
}

///|
/// Create a hardware/platform decoder for `mime` (e.g. `"video/avc"`, `"video/hevc"`, `"audio/mp4a-latm"`).
pub fn NativeMediaCodec::create_decoder(
  mime : String,
) -> NativeMediaCodec raise JniError {
  require_mediacodec()
  let c_mime = match ndk_c_utf8(mime) {
    Some(b) => b
    None => raise Missing
  }
  let raw = jni_mediacodec_create(c_mime, 0)
  if jni_mediacodec_is_closed(raw) != 0 {
    raise Missing
  }
  { raw, }
}

///|
/// Create a hardware/platform encoder for `mime` (e.g. `"video/avc"`).
pub fn NativeMediaCodec::create_encoder(
  mime : String,
) -> NativeMediaCodec raise JniError {
  require_mediacodec()
  let c_mime = match ndk_c_utf8(mime) {
    Some(b) => b
    None => raise Missing
  }
  let raw = jni_mediacodec_create(c_mime, 1)
  if jni_mediacodec_is_closed(raw) != 0 {
    raise Missing
  }
  { raw, }
}

///|
/// Configure this codec for video decoding or encoding, optionally targeting an
/// `ANativeWindow*` pointer (`surface_window_ptr`) for zero-copy GPU presentation.
pub fn NativeMediaCodec::configure_video(
  self : NativeMediaCodec,
  mime : String,
  width : Int32,
  height : Int32,
  surface_window_ptr~ : UInt64 = 0UL,
  bitrate~ : Int32 = 0,
  frame_rate~ : Int32 = 30,
  i_frame_interval~ : Int32 = 1,
  color_format~ : Int32 = 0,
  encoder~ : Bool = false,
) -> Unit raise JniError {
  require_mediacodec()
  if self.is_closed() || width <= 0 || height <= 0 {
    raise Missing
  }
  let c_mime = match ndk_c_utf8(mime) {
    Some(b) => b
    None => raise Missing
  }
  let rc = jni_mediacodec_configure_video(
    self.raw,
    c_mime,
    width,
    height,
    surface_window_ptr,
    bitrate,
    frame_rate,
    i_frame_interval,
    color_format,
    if encoder {
      1
    } else {
      0
    },
  )
  if rc != 0 {
    raise Missing
  }
}

///|
/// Start the configured codec (`AMediaCodec_start`).
pub fn NativeMediaCodec::start(self : NativeMediaCodec) -> Unit raise JniError {
  require_mediacodec()
  if jni_mediacodec_start(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Stop the running codec (`AMediaCodec_stop`).
pub fn NativeMediaCodec::stop(self : NativeMediaCodec) -> Unit raise JniError {
  require_mediacodec()
  if jni_mediacodec_stop(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Flush queued input and output buffers (`AMediaCodec_flush`).
pub fn NativeMediaCodec::flush(self : NativeMediaCodec) -> Unit raise JniError {
  require_mediacodec()
  if jni_mediacodec_flush(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Stop and release the underlying `AMediaCodec` immediately (idempotent).
pub fn NativeMediaCodec::close(self : NativeMediaCodec) -> Unit {
  jni_mediacodec_close(self.raw)
}

///|
/// True once `close()` has run or the native codec handle is null.
pub fn NativeMediaCodec::is_closed(self : NativeMediaCodec) -> Bool {
  jni_mediacodec_is_closed(self.raw) != 0
}

///|
/// Dequeue an available input buffer index (`AMediaCodec_dequeueInputBuffer`),
/// returning `-1` when none is available within `timeout_us`.
pub fn NativeMediaCodec::dequeue_input_buffer(
  self : NativeMediaCodec,
  timeout_us : Int64,
) -> Int32 raise JniError {
  require_mediacodec()
  if self.is_closed() {
    raise Missing
  }
  jni_mediacodec_dequeue_input(self.raw, timeout_us)
}

///|
/// Copy `data` (zero-copy `BytesView`) into input buffer `index` and submit it
/// with `presentation_time_us` and `flags` (`AMediaCodec_queueInputBuffer`).
pub fn NativeMediaCodec::queue_input_buffer(
  self : NativeMediaCodec,
  index : Int32,
  data : BytesView,
  presentation_time_us : Int64,
  flags~ : Int32 = 0,
) -> Unit raise JniError {
  require_mediacodec()
  if self.is_closed() || index < 0 {
    raise Missing
  }
  if jni_mediacodec_queue_input(
      self.raw,
      index,
      data.data(),
      data.start_offset(),
      data.length(),
      presentation_time_us,
      flags,
    ) !=
    0 {
    raise Missing
  }
}

///|
/// Dequeue an output buffer or format-change event (`AMediaCodec_dequeueOutputBuffer`).
pub fn NativeMediaCodec::dequeue_output_buffer(
  self : NativeMediaCodec,
  timeout_us : Int64,
) -> CodecOutput raise JniError {
  require_mediacodec()
  if self.is_closed() {
    raise Missing
  }
  let out_info : FixedArray[Int32] = FixedArray::make(4, 0)
  let out_pts : FixedArray[Int64] = FixedArray::make(1, 0L)
  let rc = jni_mediacodec_dequeue_output(
    self.raw,
    timeout_us,
    out_info,
    out_pts,
  )
  if rc == 0 {
    CodecOutput::Buffer(
      index=out_info[0],
      offset=out_info[1],
      size=out_info[2],
      presentation_time_us=out_pts[0],
      flags=out_info[3],
    )
  } else if rc == -1 {
    CodecOutput::TryAgainLater
  } else if rc == -2 {
    CodecOutput::FormatChanged
  } else if rc == -3 {
    CodecOutput::BuffersChanged
  } else {
    raise Missing
  }
}

///|
/// Copy decoded/encoded bytes from output buffer `index` into `dst[dst_offset..]`.
/// Returns the number of bytes copied.
pub fn NativeMediaCodec::read_output_buffer(
  self : NativeMediaCodec,
  index : Int32,
  dst : FixedArray[Byte],
  dst_offset~ : Int32 = 0,
  max_len? : Int32,
) -> Int32 raise JniError {
  require_mediacodec()
  if self.is_closed() ||
    index < 0 ||
    dst_offset < 0 ||
    dst_offset > dst.length() {
    raise Missing
  }
  let eff_len = match max_len {
    Some(n) => n
    None => dst.length() - dst_offset
  }
  if eff_len < 0 {
    raise Missing
  }
  let n = jni_mediacodec_read_output(self.raw, index, dst, dst_offset, eff_len)
  if n < 0 {
    raise Missing
  }
  n
}

///|
/// Release output buffer `index`, optionally rendering it directly onto the
/// configured `ANativeWindow` surface (`render = true`).
pub fn NativeMediaCodec::release_output_buffer(
  self : NativeMediaCodec,
  index : Int32,
  render~ : Bool = false,
) -> Unit raise JniError {
  require_mediacodec()
  if self.is_closed() || index < 0 {
    raise Missing
  }
  if jni_mediacodec_release_output(self.raw, index, if render { 1 } else { 0 }) !=
    0 {
    raise Missing
  }
}

///|
/// Query the negotiated output video format (`width`, `height`, `stride`,
/// `slice_height`, `color_format`).
pub fn NativeMediaCodec::output_video_format(
  self : NativeMediaCodec,
) -> VideoFormatInfo raise JniError {
  require_mediacodec()
  if self.is_closed() {
    raise Missing
  }
  let raw : FixedArray[Int32] = FixedArray::make(5, 0)
  if jni_mediacodec_output_format(self.raw, raw) != 0 {
    raise Missing
  }
  {
    width: raw[0],
    height: raw[1],
    stride: raw[2],
    slice_height: raw[3],
    color_format: raw[4],
  }
}
