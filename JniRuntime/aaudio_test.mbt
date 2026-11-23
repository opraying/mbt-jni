///|
test "AAudioOutputStream raises unavailable on host and AudioFrameClock computes seconds" {
  let clock : @JniRuntime.AudioFrameClock = {
    frame_position: 24000L,
    time_nanos: 500_000_000L,
    sample_rate: 48000,
    buffered_frames: 512,
    frames_rendered: 24000L,
    xrun_count: 0,
  }
  assert_eq(clock.current_time_seconds(), 0.5)
  let zero_clock : @JniRuntime.AudioFrameClock = {
    frame_position: 0L,
    time_nanos: 0L,
    sample_rate: 0,
    buffered_frames: 0,
    frames_rendered: 0L,
    xrun_count: 0,
  }
  assert_eq(zero_clock.current_time_seconds(), 0.0)

  if @JniRuntime.is_android() {
    return
  }
  assert_true(!@JniRuntime.aaudio_supported())
  let mut unavail = false
  try {
    ignore(@JniRuntime.AAudioOutputStream::open())
  } catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
