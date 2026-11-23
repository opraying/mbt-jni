///|
/// port-status: smoke
test "media player starts with no video" {
  if !@JniHarness.on_device() {
    return
  }
  let player = @AndroidMedia.MediaPlayer::new()
  assert_eq(player.video_width(), 0)
  assert_eq(player.video_height(), 0)
}

///|
/// port-status: smoke
test "AudioOutputStream plays float32 PCM buffer and reports frame clock" {
  if !@JniHarness.on_device() || !@AndroidMedia.audio_output_supported() {
    return
  }
  let stream = @AndroidMedia.AudioOutputStream::open(
    sample_rate=48000,
    channels=2,
    ring_capacity_frames=4096,
    low_latency=true,
  )
  defer stream.close()
  let buf : FixedArray[Float] = FixedArray::make(512 * 2, 0.0)
  assert_eq(stream.push_f32_samples(buf), 512)
  stream.start()
  @JniHarness.sleep_ms(40)
  let clk = stream.frame_clock()
  assert_true(clk.sample_rate > 0)
  assert_true(stream.current_time_seconds() >= 0.0)
  stream.pause()
  stream.close()
  assert_true(stream.is_closed())
}
