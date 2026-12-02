///|
/// - **Overlay**: raii-async

///|
/// Returns `true` when the native low-latency `AAudio` float32 PCM capture
/// backend is available on this device (Android API 26+).
pub fn audio_input_supported() -> Bool {
  @JniRuntime.aaudio_input_supported()
}

///|
/// Low-latency float32 interleaved PCM microphone capture stream backed by NDK
/// `AAudio` (`AAUDIO_DIRECTION_INPUT`) and a wait-free SPSC capture ring buffer.
pub struct AudioInputStream {
  priv inner : @JniRuntime.AAudioInputStream
}

///|
/// Opens an interleaved float32 PCM capture stream (`sample_rate` Hz, `channels`).
/// Pass `input_preset` (`AAUDIO_INPUT_PRESET_*`, API 28+; `0` keeps the system
/// default). Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub fn AudioInputStream::open(
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 1,
  ring_capacity_frames~ : Int32 = 8192,
  low_latency~ : Bool = true,
  input_preset~ : Int32 = 0,
) -> AudioInputStream raise @JniRuntime.JniError {
  let inner = @JniRuntime.AAudioInputStream::open(
    sample_rate~,
    channels~,
    ring_capacity_frames~,
    low_latency~,
    input_preset~,
  )
  { inner, }
}

///|
/// Starts capturing PCM frames into the lock-free capture ring buffer.
pub fn AudioInputStream::start(
  self : AudioInputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.start()
}

///|
/// Pauses capturing audio (falls back to stop on input streams where pause is
/// unimplemented).
pub fn AudioInputStream::pause(
  self : AudioInputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.pause()
}

///|
/// Stops capturing audio; the stream can be restarted via `start()`.
pub fn AudioInputStream::stop(
  self : AudioInputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.stop()
}

///|
/// Permanently stops and closes the capture stream and releases OS resources.
pub fn AudioInputStream::close(self : AudioInputStream) -> Unit {
  self.inner.close()
}

///|
/// Returns `true` once `close()` has run or the handle is inactive.
pub fn AudioInputStream::is_closed(self : AudioInputStream) -> Bool {
  self.inner.is_closed()
}

///|
/// Returns the current `AAudio` stream state (`AAUDIO_STATE_*`).
pub fn AudioInputStream::state(self : AudioInputStream) -> Int32 {
  self.inner.state()
}

///|
/// Negotiated hardware capture sample rate in Hz, or `-1` when closed.
pub fn AudioInputStream::sample_rate(self : AudioInputStream) -> Int32 {
  self.inner.sample_rate()
}

///|
/// Negotiated capture channel count, or `-1` when closed.
pub fn AudioInputStream::channels(self : AudioInputStream) -> Int32 {
  self.inner.channels()
}

///|
/// Audio hardware burst size in frames, or `-1` when closed.
pub fn AudioInputStream::frames_per_burst(self : AudioInputStream) -> Int32 {
  self.inner.frames_per_burst()
}

///|
/// Power-of-two capacity of the internal SPSC capture ring in frames.
pub fn AudioInputStream::ring_capacity_frames(self : AudioInputStream) -> Int32 {
  self.inner.ring_capacity_frames()
}

///|
/// Number of captured frames currently available to read without blocking.
pub fn AudioInputStream::available_read_frames(
  self : AudioInputStream,
) -> Int32 {
  self.inner.available_read_frames()
}

///|
/// Total capture overrun count (ring overflows + AAudio XRuns).
pub fn AudioInputStream::overrun_count(self : AudioInputStream) -> Int32 {
  self.inner.overrun_count()
}

///|
/// Drains up to `frame_count` interleaved float32 frames from the capture ring
/// into `dst` starting at `frame_offset` frames without JNI calls or allocations.
pub fn AudioInputStream::pull_f32_samples(
  self : AudioInputStream,
  dst : FixedArray[Float],
  frame_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.read_f32_samples(dst, frame_offset~, frame_count?)
}

///|
/// Drains up to `frame_count` interleaved little-endian float32 frames from the
/// capture ring into `dst` starting at `byte_offset`.
pub fn AudioInputStream::pull_f32_bytes(
  self : AudioInputStream,
  dst : FixedArray[Byte],
  byte_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.read_f32_bytes(dst, byte_offset~, frame_count?)
}
