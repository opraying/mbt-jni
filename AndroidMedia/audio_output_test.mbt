///|
test "AudioOutputStream facade raises unavailable on host" {
  let clock : @AndroidMedia.AudioFrameClock = {
    frame_position: 48000L,
    time_nanos: 1_000_000_000L,
    sample_rate: 48000,
    buffered_frames: 0,
    frames_rendered: 48000L,
    xrun_count: 0,
  }
  assert_eq(clock.current_time_seconds(), 1.0)
  if @JniRuntime.is_android() {
    return
  }
  assert_true(!@AndroidMedia.audio_output_supported())
  let mut unavail = false
  try {
    ignore(@AndroidMedia.AudioOutputStream::open())
  } catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
