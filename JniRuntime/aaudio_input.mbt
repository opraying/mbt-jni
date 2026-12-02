///|
priv type AAudioInputHandle

///|
extern "C" fn jni_aaudio_input_supported() -> Int32 = "jni_aaudio_input_supported"

///|
extern "C" fn jni_aaudio_input_open(
  sample_rate : Int32,
  channels : Int32,
  ring_capacity_frames : Int32,
  low_latency : Int32,
  input_preset : Int32,
) -> AAudioInputHandle = "jni_aaudio_input_open"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_start(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_start"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_pause(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_pause"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_stop(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_stop"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_close(handle : AAudioInputHandle) -> Unit = "jni_aaudio_input_close"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_is_closed(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_is_closed"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_state(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_state"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_sample_rate(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_sample_rate"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_channels(handle : AAudioInputHandle) -> Int32 = "jni_aaudio_input_channels"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_frames_per_burst(
  handle : AAudioInputHandle,
) -> Int32 = "jni_aaudio_input_frames_per_burst"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_ring_capacity(
  handle : AAudioInputHandle,
) -> Int32 = "jni_aaudio_input_ring_capacity"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_available_read_frames(
  handle : AAudioInputHandle,
) -> Int32 = "jni_aaudio_input_available_read_frames"

///|
#borrow(handle)
extern "C" fn jni_aaudio_input_overrun_count(
  handle : AAudioInputHandle,
) -> Int32 = "jni_aaudio_input_overrun_count"

///|
#borrow(handle, dst)
extern "C" fn jni_aaudio_input_read_f32(
  handle : AAudioInputHandle,
  dst : FixedArray[Float],
  frame_offset : Int32,
  frame_count : Int32,
) -> Int32 = "jni_aaudio_input_read_f32"

///|
#borrow(handle, dst)
extern "C" fn jni_aaudio_input_read_f32_bytes(
  handle : AAudioInputHandle,
  dst : FixedArray[Byte],
  byte_offset : Int32,
  frame_count : Int32,
) -> Int32 = "jni_aaudio_input_read_f32_bytes"

///|
/// Return `true` when the native low-latency `AAudio` float32 PCM input backend
/// is available on this device (Android API 26+ with `libaaudio.so`).
pub fn aaudio_input_supported() -> Bool {
  jni_aaudio_input_supported() != 0
}

///|
/// Low-latency float32 interleaved PCM microphone capture stream backed by NDK
/// `AAudio` (`AAUDIO_DIRECTION_INPUT`, dynamically loaded from `libaaudio.so`)
/// and a wait-free SPSC capture ring buffer.
/// Automatically stops and closes the native stream on `close()` or GC.
pub struct AAudioInputStream {
  priv raw : AAudioInputHandle
}

///|
/// Open an `AAudio` float32 input (capture) stream with a lock-free SPSC ring
/// buffer. Pass `input_preset` (`AAUDIO_INPUT_PRESET_*`, API 28+; `0` keeps
/// the system default). Raises `JniError::unavailable()` on non-Android hosts
/// or if `libaaudio.so` cannot load.
pub fn AAudioInputStream::open(
  sample_rate~ : Int32 = 48000,
  channels~ : Int32 = 1,
  ring_capacity_frames~ : Int32 = 8192,
  low_latency~ : Bool = true,
  input_preset~ : Int32 = 0,
) -> AAudioInputStream raise JniError {
  if jni_aaudio_input_supported() == 0 {
    raise JniError::unavailable()
  }
  if sample_rate < 0 ||
    channels <= 0 ||
    channels > 8 ||
    ring_capacity_frames <= 0 ||
    input_preset < 0 {
    raise Missing
  }
  let raw = jni_aaudio_input_open(
    sample_rate,
    channels,
    ring_capacity_frames,
    if low_latency {
      1
    } else {
      0
    },
    input_preset,
  )
  if jni_aaudio_input_is_closed(raw) != 0 {
    raise Missing
  }
  { raw, }
}

///|
/// Start capturing PCM audio frames into the internal SPSC ring buffer.
pub fn AAudioInputStream::start(
  self : AAudioInputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_input_start(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Pause capturing audio (falls back to `AAudioStream_requestStop` on Android
/// input streams where pause is unimplemented).
pub fn AAudioInputStream::pause(
  self : AAudioInputStream,
) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_input_pause(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Stop capturing audio; the stream can be restarted via `start()`.
pub fn AAudioInputStream::stop(self : AAudioInputStream) -> Unit raise JniError {
  if self.is_closed() {
    raise Missing
  }
  if jni_aaudio_input_stop(self.raw) != 0 {
    raise Missing
  }
}

///|
/// Stop and close the underlying `AAudioStream` and release the capture ring.
/// Safe and idempotent to call multiple times.
pub fn AAudioInputStream::close(self : AAudioInputStream) -> Unit {
  jni_aaudio_input_close(self.raw)
}

///|
/// Return `true` once `close()` has run or the handle is inactive.
pub fn AAudioInputStream::is_closed(self : AAudioInputStream) -> Bool {
  jni_aaudio_input_is_closed(self.raw) != 0
}

///|
/// Current stream state (`AAUDIO_STATE_OPEN`, `RUNNING`, `PAUSED`, `CLOSED`,
/// or `DISCONNECTED`).
pub fn AAudioInputStream::state(self : AAudioInputStream) -> Int32 {
  jni_aaudio_input_state(self.raw)
}

///|
/// Negotiated hardware sample rate in Hz, or `-1` when closed.
pub fn AAudioInputStream::sample_rate(self : AAudioInputStream) -> Int32 {
  jni_aaudio_input_sample_rate(self.raw)
}

///|
/// Negotiated channel count, or `-1` when closed.
pub fn AAudioInputStream::channels(self : AAudioInputStream) -> Int32 {
  jni_aaudio_input_channels(self.raw)
}

///|
/// Audio hardware burst size in frames, or `-1` when closed.
pub fn AAudioInputStream::frames_per_burst(self : AAudioInputStream) -> Int32 {
  jni_aaudio_input_frames_per_burst(self.raw)
}

///|
/// Power-of-two capacity of the internal SPSC capture ring in frames, or `-1` when closed.
pub fn AAudioInputStream::ring_capacity_frames(
  self : AAudioInputStream,
) -> Int32 {
  jni_aaudio_input_ring_capacity(self.raw)
}

///|
/// Number of captured frames currently available to read without blocking.
pub fn AAudioInputStream::available_read_frames(
  self : AAudioInputStream,
) -> Int32 {
  let n = jni_aaudio_input_available_read_frames(self.raw)
  if n < 0 {
    0
  } else {
    n
  }
}

///|
/// Total capture overrun count (SPSC ring overflow callbacks + AAudio XRun count).
pub fn AAudioInputStream::overrun_count(self : AAudioInputStream) -> Int32 {
  let n = jni_aaudio_input_overrun_count(self.raw)
  if n < 0 {
    0
  } else {
    n
  }
}

///|
/// Drain up to `frame_count` interleaved float32 frames from the capture ring
/// into `dst` starting at `frame_offset` frames. Returns the number of frames
/// actually read (`0 <= read <= frame_count`).
pub fn AAudioInputStream::read_f32_samples(
  self : AAudioInputStream,
  dst : FixedArray[Float],
  frame_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise JniError {
  if self.is_closed() {
    raise Missing
  }
  let ch = jni_aaudio_input_channels(self.raw)
  if ch <= 0 || frame_offset < 0 {
    raise Missing
  }
  let total_frames = dst.length() / ch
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
  let read = jni_aaudio_input_read_f32(self.raw, dst, frame_offset, n)
  if read < 0 {
    raise Missing
  }
  read
}

///|
/// Drain up to `frame_count` interleaved little-endian float32 frames from the
/// capture ring into `dst` starting at `byte_offset`. Returns the number of
/// frames actually read.
pub fn AAudioInputStream::read_f32_bytes(
  self : AAudioInputStream,
  dst : FixedArray[Byte],
  byte_offset~ : Int32 = 0,
  frame_count? : Int32,
) -> Int32 raise JniError {
  if self.is_closed() {
    raise Missing
  }
  let ch = jni_aaudio_input_channels(self.raw)
  if ch <= 0 || byte_offset < 0 || byte_offset > dst.length() {
    raise Missing
  }
  let frame_bytes = ch * 4
  let rem_frames = (dst.length() - byte_offset) / frame_bytes
  let n = match frame_count {
    Some(v) => v
    None => rem_frames
  }
  if n < 0 || n > rem_frames {
    raise Missing
  }
  let read = jni_aaudio_input_read_f32_bytes(self.raw, dst, byte_offset, n)
  if read < 0 {
    raise Missing
  }
  read
}
