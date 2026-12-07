///|
test "AAudio lock-free ring buffer C self-test and closed-handle ABI coverage" {
  assert_eq(jni_aaudio_ring_self_test(), 1)
  let h = jni_aaudio_open(48000, 2, 1024, 1)
  assert_eq(jni_aaudio_is_closed(h), 1)
  assert_true(jni_aaudio_sample_rate(h) < 0)
  assert_true(jni_aaudio_channels(h) < 0)
  assert_true(jni_aaudio_frames_per_burst(h) < 0)
  assert_true(jni_aaudio_ring_capacity(h) < 0)
  assert_true(jni_aaudio_buffered_frames(h) < 0)
  assert_true(jni_aaudio_available_write_frames(h) < 0)
  assert_eq(jni_aaudio_is_low_latency(h), 0)
  assert_eq(jni_aaudio_state(h), AAUDIO_STATE_CLOSED)
  assert_true(jni_aaudio_xrun_count(h) < 0)
  assert_true(jni_aaudio_start(h) < 0)
  assert_true(jni_aaudio_pause(h) < 0)
  assert_true(jni_aaudio_resume(h) < 0)
  assert_true(jni_aaudio_flush(h) < 0)
  jni_aaudio_close(h)
  let samples : FixedArray[Float] = [0.0, 0.0]
  assert_true(jni_aaudio_push_f32(h, samples, 0, 1) < 0)
  assert_true(
    jni_aaudio_push_f32_bytes(h, b"\x00\x00\x00\x00\x00\x00\x00\x00", 0, 1) < 0,
  )
  let clock : FixedArray[Int64] = FixedArray::make(6, 0L)
  assert_true(jni_aaudio_frame_clock(h, clock) < 0)
}

///|
extern "C" fn jni_aaudio_ring_self_test() -> Int32 = "jni_aaudio_ring_self_test"
