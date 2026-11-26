///|
/// - **Overlay**: raii-async

///|
/// Returns `true` when the native low-latency `AAudio` float32 PCM backend is
/// available on this device.
pub fn audio_output_supported() -> Bool {
  @JniRuntime.aaudio_supported()
}

///|
/// Hardware/callback frame clock snapshot for an `AudioOutputStream`.
pub(all) struct AudioFrameClock {
  frame_position : Int64
  time_nanos : Int64
  sample_rate : Int32
  buffered_frames : Int32
  frames_rendered : Int64
  xrun_count : Int32
}

///|
pub impl Eq for AudioFrameClock with fn equal(self, other) {
  self.frame_position == other.frame_position &&
  self.time_nanos == other.time_nanos &&
  self.sample_rate == other.sample_rate &&
  self.buffered_frames == other.buffered_frames &&
  self.frames_rendered == other.frames_rendered &&
  self.xrun_count == other.xrun_count
}

///|
pub extend AudioFrameClock with Eq::{equal, not_equal}

///|
pub impl Show for AudioFrameClock with fn output(self, logger) {
  logger.write_string(
    "AudioFrameClock(pos=\{self.frame_position}, rate=\{self.sample_rate}, buffered=\{self.buffered_frames}, rendered=\{self.frames_rendered}, xruns=\{self.xrun_count})",
  )
}

///|
pub extend AudioFrameClock with Show::{output, to_string}

///|
/// Stream playback time in seconds (`frame_position / sample_rate`).
pub fn AudioFrameClock::current_time_seconds(self : AudioFrameClock) -> Double {
  if self.sample_rate <= 0 || self.frame_position <= 0L {
    0.0
  } else {
    self.frame_position.to_double() / self.sample_rate.to_double()
  }
}

///|
/// Low-latency float32 interleaved PCM audio output stream backed by NDK `AAudio`
/// and a wait-free SPSC ring buffer.
pub struct AudioOutputStream {
  priv inner : @JniRuntime.AAudioOutputStream
}

///|
/// Opens an interleaved float32 PCM output stream (`sample_rate` Hz, `channels`).
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub fn AudioOutputStream::open(
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 2,
  ring_capacity_frames~ : Int32 = 8192,
  low_latency~ : Bool = true,
) -> AudioOutputStream raise @JniRuntime.JniError {
  let inner = @JniRuntime.AAudioOutputStream::open(
    sample_rate~,
    channels~,
    ring_capacity_frames~,
    low_latency~,
  )
  { inner, }
}

///|
pub fn AudioOutputStream::start(
  self : AudioOutputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.start()
}

///|
pub fn AudioOutputStream::pause(
  self : AudioOutputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.pause()
}

///|
pub fn AudioOutputStream::resume_(
  self : AudioOutputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.resume_()
}

///|
pub fn AudioOutputStream::flush(
  self : AudioOutputStream,
) -> Unit raise @JniRuntime.JniError {
  self.inner.flush()
}

///|
pub fn AudioOutputStream::close(self : AudioOutputStream) -> Unit {
  self.inner.close()
}

///|
pub fn AudioOutputStream::is_closed(self : AudioOutputStream) -> Bool {
  self.inner.is_closed()
}

///|
/// Enqueues up to `frame_count` interleaved float32 frames into the lock-free
/// ring buffer. Returns the number of frames accepted.
pub fn AudioOutputStream::push_f32_samples(
  self : AudioOutputStream,
  samples : FixedArray[Float],
  frame_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.push_f32_samples(samples, frame_offset~, frame_count?)
}

///|
/// Enqueues up to `frame_count` interleaved little-endian float32 frames from
/// `pcm` into the lock-free ring buffer. Returns the number of frames accepted.
pub fn AudioOutputStream::push_f32_bytes(
  self : AudioOutputStream,
  pcm : Bytes,
  byte_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  self.inner.push_f32_bytes(pcm, byte_offset~, frame_count?)
}

///|
pub fn AudioOutputStream::sample_rate(self : AudioOutputStream) -> Int32 {
  self.inner.sample_rate()
}

///|
pub fn AudioOutputStream::channels(self : AudioOutputStream) -> Int32 {
  self.inner.channels()
}

///|
pub fn AudioOutputStream::frames_per_burst(self : AudioOutputStream) -> Int32 {
  self.inner.frames_per_burst()
}

///|
pub fn AudioOutputStream::ring_capacity_frames(
  self : AudioOutputStream,
) -> Int32 {
  self.inner.ring_capacity_frames()
}

///|
pub fn AudioOutputStream::buffered_frames(self : AudioOutputStream) -> Int32 {
  self.inner.buffered_frames()
}

///|
pub fn AudioOutputStream::available_write_frames(
  self : AudioOutputStream,
) -> Int32 {
  self.inner.available_write_frames()
}

///|
pub fn AudioOutputStream::is_low_latency(self : AudioOutputStream) -> Bool {
  self.inner.is_low_latency()
}

///|
pub fn AudioOutputStream::state(self : AudioOutputStream) -> Int32 {
  self.inner.state()
}

///|
pub fn AudioOutputStream::xrun_count(self : AudioOutputStream) -> Int32 {
  self.inner.xrun_count()
}

///|
pub fn AudioOutputStream::frame_clock(
  self : AudioOutputStream,
) -> AudioFrameClock raise @JniRuntime.JniError {
  let c = self.inner.frame_clock()
  {
    frame_position: c.frame_position,
    time_nanos: c.time_nanos,
    sample_rate: c.sample_rate,
    buffered_frames: c.buffered_frames,
    frames_rendered: c.frames_rendered,
    xrun_count: c.xrun_count,
  }
}

///|
pub fn AudioOutputStream::current_time_seconds(
  self : AudioOutputStream,
) -> Double raise @JniRuntime.JniError {
  self.inner.current_time_seconds()
}
