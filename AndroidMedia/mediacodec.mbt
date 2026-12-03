///|
/// - **Overlay**: raii-async

///|
/// Returns `true` when Android NDK `libmediandk.so` hardware `AMediaCodec` is
/// available on this device.
pub fn native_mediacodec_supported() -> Bool {
  @JniRuntime.mediacodec_supported()
}

///|
/// Hardware video/audio codec stream backed by Android NDK `AMediaCodec`
/// (`libmediandk.so`) with zero-copy `ANativeWindow` surface rendering.
pub struct MediaCodecStream {
  priv inner : @JniRuntime.NativeMediaCodec
}

///|
/// Create a hardware decoder for `mime` (e.g. `"video/avc"`, `"video/hevc"`).
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub fn MediaCodecStream::create_decoder(
  mime : String,
) -> MediaCodecStream raise @JniRuntime.JniError {
  { inner: @JniRuntime.NativeMediaCodec::create_decoder(mime), }
}

///|
/// Create a hardware encoder for `mime` (e.g. `"video/avc"`).
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub fn MediaCodecStream::create_encoder(
  mime : String,
) -> MediaCodecStream raise @JniRuntime.JniError {
  { inner: @JniRuntime.NativeMediaCodec::create_encoder(mime), }
}

///|
/// Configure this codec for video decoding or encoding, optionally rendering
/// directly onto an `ANativeWindow*` (`surface_window_ptr`).
pub fn MediaCodecStream::configure_video(
  self : MediaCodecStream,
  mime : String,
  width : Int32,
  height : Int32,
  surface_window_ptr~ : UInt64 = 0UL,
  bitrate~ : Int32 = 0,
  frame_rate~ : Int32 = 30,
  i_frame_interval~ : Int32 = 1,
  color_format~ : Int32 = 0,
  encoder~ : Bool = false,
) -> Unit raise @JniRuntime.JniError {
  self.inner.configure_video(
    mime,
    width,
    height,
    surface_window_ptr~,
    bitrate~,
    frame_rate~,
    i_frame_interval~,
    color_format~,
    encoder~,
  )
}

///|
/// Start processing frames on this codec.
pub fn MediaCodecStream::start(
  self : MediaCodecStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.start()
}

///|
/// Stop processing frames on this codec.
pub fn MediaCodecStream::stop(
  self : MediaCodecStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.stop()
}

///|
/// Flush queued input and output buffers.
pub fn MediaCodecStream::flush(
  self : MediaCodecStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.flush()
}

///|
/// Permanently stop and release the underlying `AMediaCodec` (idempotent).
pub fn MediaCodecStream::close(self : MediaCodecStream) -> Unit {
  self.inner.close()
}

///|
/// True once `close()` has run or the native codec handle is inactive.
pub fn MediaCodecStream::is_closed(self : MediaCodecStream) -> Bool {
  self.inner.is_closed()
}

///|
/// Dequeue an available input buffer index, or `-1` on timeout.
pub fn MediaCodecStream::dequeue_input_buffer(
  self : MediaCodecStream,
  timeout_us : Int64,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.dequeue_input_buffer(timeout_us)
}

///|
/// Submit encoded/raw input bytes (`BytesView`) into input buffer `index`.
pub fn MediaCodecStream::queue_input_buffer(
  self : MediaCodecStream,
  index : Int32,
  data : BytesView,
  presentation_time_us : Int64,
  flags~ : Int32 = 0,
) -> Unit raise @JniRuntime.JniError {
  self.inner.queue_input_buffer(index, data, presentation_time_us, flags~)
}

///|
/// Dequeue the next output buffer or format-change notification.
pub fn MediaCodecStream::dequeue_output_buffer(
  self : MediaCodecStream,
  timeout_us : Int64,
) -> @JniRuntime.CodecOutput raise @JniRuntime.JniError {
  self.inner.dequeue_output_buffer(timeout_us)
}

///|
/// Copy output buffer `index` bytes into `dst[dst_offset..]`.
pub fn MediaCodecStream::read_output_buffer(
  self : MediaCodecStream,
  index : Int32,
  dst : FixedArray[Byte],
  dst_offset~ : Int32 = 0,
  max_len? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.read_output_buffer(index, dst, dst_offset~, max_len?)
}

///|
/// Release output buffer `index`, optionally rendering directly to the
/// configured surface (`render = true`).
pub fn MediaCodecStream::release_output_buffer(
  self : MediaCodecStream,
  index : Int32,
  render~ : Bool = false,
) -> Unit raise @JniRuntime.JniError {
  self.inner.release_output_buffer(index, render~)
}

///|
/// Query the negotiated output video format (`width`, `height`, `stride`,
/// `slice_height`, `color_format`).
pub fn MediaCodecStream::output_video_format(
  self : MediaCodecStream,
) -> @JniRuntime.VideoFormatInfo raise @JniRuntime.JniError {
  self.inner.output_video_format()
}
