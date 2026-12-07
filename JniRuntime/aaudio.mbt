///|
pub const AAUDIO_STATE_OPEN : Int32 = 0

///|
pub const AAUDIO_STATE_RUNNING : Int32 = 1

///|
pub const AAUDIO_STATE_PAUSED : Int32 = 2

///|
pub const AAUDIO_STATE_CLOSED : Int32 = 3

///|
pub const AAUDIO_STATE_DISCONNECTED : Int32 = 4

///|
priv type AAudioStreamHandle

///|
extern "C" fn jni_aaudio_supported() -> Int32 = "jni_aaudio_supported"

///|
extern "C" fn jni_aaudio_open(
  sample_rate : Int32,
  channels : Int32,
  ring_capacity_frames : Int32,
  low_latency : Int32,
) -> AAudioStreamHandle = "jni_aaudio_open"

///|
#borrow(handle)
extern "C" fn jni_aaudio_is_closed(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_is_closed"

///|
#borrow(handle)
extern "C" fn jni_aaudio_start(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_start"

///|
#borrow(handle)
extern "C" fn jni_aaudio_pause(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_pause"

///|
#borrow(handle)
extern "C" fn jni_aaudio_resume(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_resume"

///|
#borrow(handle)
extern "C" fn jni_aaudio_flush(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_flush"

///|
#borrow(handle)
extern "C" fn jni_aaudio_close(handle : AAudioStreamHandle) -> Unit = "jni_aaudio_close"

///|
#borrow(handle, samples)
extern "C" fn jni_aaudio_push_f32(
  handle : AAudioStreamHandle,
  samples : FixedArray[Float],
  frame_offset : Int32,
  frame_count : Int32,
) -> Int32 = "jni_aaudio_push_f32"

///|
#borrow(handle, pcm)
extern "C" fn jni_aaudio_push_f32_bytes(
  handle : AAudioStreamHandle,
  pcm : Bytes,
  byte_offset : Int32,
  frame_count : Int32,
) -> Int32 = "jni_aaudio_push_f32_bytes"

///|
#borrow(handle)
extern "C" fn jni_aaudio_sample_rate(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_sample_rate"

///|
#borrow(handle)
extern "C" fn jni_aaudio_channels(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_channels"

///|
#borrow(handle)
extern "C" fn jni_aaudio_frames_per_burst(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_frames_per_burst"

///|
#borrow(handle)
extern "C" fn jni_aaudio_ring_capacity(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_ring_capacity"

///|
#borrow(handle)
extern "C" fn jni_aaudio_buffered_frames(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_buffered_frames"

///|
#borrow(handle)
extern "C" fn jni_aaudio_available_write_frames(
  handle : AAudioStreamHandle,
) -> Int32 = "jni_aaudio_available_write_frames"

///|
#borrow(handle)
extern "C" fn jni_aaudio_is_low_latency(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_is_low_latency"

///|
#borrow(handle)
extern "C" fn jni_aaudio_state(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_state"

///|
#borrow(handle)
extern "C" fn jni_aaudio_xrun_count(handle : AAudioStreamHandle) -> Int32 = "jni_aaudio_xrun_count"

///|
#borrow(handle, out_fields)
extern "C" fn jni_aaudio_frame_clock(
  handle : AAudioStreamHandle,
  out_fields : FixedArray[Int64],
) -> Int32 = "jni_aaudio_frame_clock"

///|
/// Returns `true` when NDK `libaaudio.so` is available (Android API 26+).
pub fn aaudio_supported() -> Bool {
  jni_aaudio_supported() != 0
}

///|
/// Hardware/callback frame clock snapshot for an `AAudioOutputStream`.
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
/// Low-latency float32 interleaved PCM output stream backed by NDK `AAudio`
/// and a wait-free SPSC ring buffer.
pub struct AAudioOutputStream {
  priv handle : AAudioStreamHandle
  priv mut closed : Bool
}

///|
/// Opens an `AAudio` float32 output stream with an internal lock-free ring buffer.
/// Raises `JniError::unavailable()` on non-Android hosts or if `libaaudio.so` cannot load.
pub fn AAudioOutputStream::open(
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 2,
  ring_capacity_frames~ : Int32 = 8192,
  low_latency~ : Bool = true,
) -> AAudioOutputStream raise JniError {
  if !aaudio_supported() {
    raise JniError::unavailable()
  }
  if sample_rate < 0 ||
    channels <= 0 ||
    channels > 8 ||
    ring_capacity_frames <= 0 {
    raise Missing
  }
  let h = jni_aaudio_open(
    sample_rate,
    channels,
    ring_capacity_frames,
    if low_latency {
      1
    } else {
      0
    },
  )
  if jni_aaudio_is_closed(h) != 0 {
    raise Missing
  }
  { handle: h, closed: false, }
}

///|
pub fn AAudioOutputStream::is_closed(self : AAudioOutputStream) -> Bool {
  self.closed || jni_aaudio_is_closed(self.handle) != 0
}

///|
pub fn AAudioOutputStream::start(
  self : AAudioOutputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_start(self.handle) != 0 {
    raise Missing
  }
}

///|
pub fn AAudioOutputStream::pause(
  self : AAudioOutputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_pause(self.handle) != 0 {
    raise Missing
  }
}

///|
pub fn AAudioOutputStream::resume_(
  self : AAudioOutputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_resume(self.handle) != 0 {
    raise Missing
  }
}

///|
pub fn AAudioOutputStream::flush(
  self : AAudioOutputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_flush(self.handle) != 0 {
    raise Missing
  }
}

///|
/// Stops and closes the underlying `AAudioStream` and frees the ring buffer.
/// Safe and idempotent to call multiple times.
pub fn AAudioOutputStream::close(self : AAudioOutputStream) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  jni_aaudio_close(self.handle)
}

///|
/// Enqueues up to `frame_count` interleaved float32 frames from `samples`
/// starting at `frame_offset` frames into the lock-free ring buffer.
/// Returns the number of frames accepted (`0 <= written <= frame_count`).
pub fn AAudioOutputStream::push_f32_samples(
  self : AAudioOutputStream,
  samples : FixedArray[Float],
  frame_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise JniError {
  if self.is_closed() {
    raise Missing
  }
  let ch = jni_aaudio_channels(self.handle)
  if ch <= 0 || frame_offset < 0 {
    raise Missing
  }
  let total_frames = samples.length() / ch
  if frame_offset > total_frames {
    raise Missing
  }
  let n = match frame_count {
    Some(v) => v
    None => total_frames - frame_offset
  }
  if n < 0 || n > total_frames - frame_offset {
    raise Missing
  }
  let written = jni_aaudio_push_f32(self.handle, samples, frame_offset, n)
  if written < 0 {
    raise Missing
  }
  written
}

///|
/// Enqueues up to `frame_count` interleaved little-endian float32 frames from
/// `pcm` starting at `byte_offset`. Returns the number of frames accepted.
pub fn AAudioOutputStream::push_f32_bytes(
  self : AAudioOutputStream,
  pcm : Bytes,
  byte_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise JniError {
  if self.is_closed() {
    raise Missing
  }
  let ch = jni_aaudio_channels(self.handle)
  if ch <= 0 || byte_offset < 0 || byte_offset > pcm.length() {
    raise Missing
  }
  let frame_bytes = ch * 4
  let rem_frames = (pcm.length() - byte_offset) / frame_bytes
  let n = match frame_count {
    Some(v) => v
    None => rem_frames
  }
  if n < 0 || n > rem_frames {
    raise Missing
  }
  let written = jni_aaudio_push_f32_bytes(self.handle, pcm, byte_offset, n)
  if written < 0 {
    raise Missing
  }
  written
}

///|
pub fn AAudioOutputStream::sample_rate(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    -1
  } else {
    jni_aaudio_sample_rate(self.handle)
  }
}

///|
pub fn AAudioOutputStream::channels(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    -1
  } else {
    jni_aaudio_channels(self.handle)
  }
}

///|
pub fn AAudioOutputStream::frames_per_burst(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    -1
  } else {
    jni_aaudio_frames_per_burst(self.handle)
  }
}

///|
pub fn AAudioOutputStream::ring_capacity_frames(
  self : AAudioOutputStream,
) -> Int32 {
  if self.is_closed() {
    -1
  } else {
    jni_aaudio_ring_capacity(self.handle)
  }
}

///|
pub fn AAudioOutputStream::buffered_frames(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    0
  } else {
    let n = jni_aaudio_buffered_frames(self.handle)
    if n < 0 {
      0
    } else {
      n
    }
  }
}

///|
pub fn AAudioOutputStream::available_write_frames(
  self : AAudioOutputStream,
) -> Int32 {
  if self.is_closed() {
    0
  } else {
    let n = jni_aaudio_available_write_frames(self.handle)
    if n < 0 {
      0
    } else {
      n
    }
  }
}

///|
pub fn AAudioOutputStream::is_low_latency(self : AAudioOutputStream) -> Bool {
  !self.is_closed() && jni_aaudio_is_low_latency(self.handle) != 0
}

///|
pub fn AAudioOutputStream::state(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    AAUDIO_STATE_CLOSED
  } else {
    jni_aaudio_state(self.handle)
  }
}

///|
pub fn AAudioOutputStream::xrun_count(self : AAudioOutputStream) -> Int32 {
  if self.is_closed() {
    0
  } else {
    let x = jni_aaudio_xrun_count(self.handle)
    if x < 0 {
      0
    } else {
      x
    }
  }
}

///|
/// Queries the current stream frame clock (`AAudioStream_getTimestamp` +
/// monotonic fallback) and ring/callback counters.
pub fn AAudioOutputStream::frame_clock(
  self : AAudioOutputStream,
) -> AudioFrameClock raise JniError {
  if self.is_closed() {
    raise Missing
  }
  let fields : FixedArray[Int64] = FixedArray::make(6, 0L)
  if jni_aaudio_frame_clock(self.handle, fields) != 0 {
    raise Missing
  }
  {
    frame_position: fields[0],
    time_nanos: fields[1],
    sample_rate: fields[2].to_int(),
    buffered_frames: fields[3].to_int(),
    frames_rendered: fields[4],
    xrun_count: fields[5].to_int(),
  }
}

///|
/// Convenience query returning `self.frame_clock().current_time_seconds()`.
pub fn AAudioOutputStream::current_time_seconds(
  self : AAudioOutputStream,
) -> Double raise JniError {
  self.frame_clock().current_time_seconds()
}
