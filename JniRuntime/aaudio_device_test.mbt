///|
/// port-status: smoke
test "AAudioOutputStream opens, accepts float32 PCM, advances frame clock, pauses, and closes" {
  if !@JniRuntime.aaudio_supported() {
    return
  }
  let stream = @JniRuntime.AAudioOutputStream::open(
    sample_rate=48000,
    channels=2,
    ring_capacity_frames=8192,
    low_latency=true,
  )
  defer stream.close()
  assert_true(stream.sample_rate() > 0)
  assert_eq(stream.channels(), 2)
  assert_true(stream.frames_per_burst() > 0)
  assert_true(stream.ring_capacity_frames() >= 8192)
  assert_eq(stream.state(), @JniRuntime.AAUDIO_STATE_OPEN)

  let frames = 1024
  let samples : FixedArray[Float] = FixedArray::make(frames * 2, 0.0)
  for i = 0; i < frames; i = i + 1 {
    let v : Float = if (i / 32) % 2 == 0 { 0.05 } else { -0.05 }
    samples[i * 2] = v
    samples[i * 2 + 1] = v
  }
  let pushed = stream.push_f32_samples(samples)
  assert_eq(pushed, frames)
  assert_eq(stream.buffered_frames(), frames)

  // Also test byte-encoded float32 push (8 bytes = 1 stereo frame)
  assert_eq(stream.push_f32_bytes(b"\x00\x00\x00\x00\x00\x00\x00\x00"), 1)

  stream.start()
  assert_eq(stream.state(), @JniRuntime.AAUDIO_STATE_RUNNING)

  @JniHarness.sleep_ms(60)
  let clock = stream.frame_clock()
  assert_true(clock.sample_rate > 0)
  assert_true(clock.time_nanos > 0L)
  assert_true(clock.frames_rendered > 0L || clock.frame_position > 0L)
  assert_true(stream.current_time_seconds() >= 0.0)

  stream.pause()
  assert_eq(stream.state(), @JniRuntime.AAUDIO_STATE_PAUSED)
  stream.flush()
  assert_eq(stream.buffered_frames(), 0)
  stream.resume_()
  assert_eq(stream.state(), @JniRuntime.AAUDIO_STATE_RUNNING)

  stream.close()
  stream.close()
  assert_true(stream.is_closed())
  assert_eq(stream.state(), @JniRuntime.AAUDIO_STATE_CLOSED)
}
