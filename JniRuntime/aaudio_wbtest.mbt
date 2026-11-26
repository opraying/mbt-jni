///|
test "AAudio lock-free ring buffer C self-test and zero-handle ABI coverage" {
  assert_eq(jni_aaudio_ring_self_test(), 1)
  assert_true(jni_aaudio_sample_rate(0UL) < 0)
  assert_true(jni_aaudio_channels(0UL) < 0)
  assert_true(jni_aaudio_frames_per_burst(0UL) < 0)
  assert_true(jni_aaudio_ring_capacity(0UL) < 0)
  assert_true(jni_aaudio_buffered_frames(0UL) < 0)
  assert_true(jni_aaudio_available_write_frames(0UL) < 0)
  assert_eq(jni_aaudio_is_low_latency(0UL), 0)
  assert_eq(jni_aaudio_state(0UL), AAUDIO_STATE_CLOSED)
  assert_true(jni_aaudio_xrun_count(0UL) < 0)
  assert_true(jni_aaudio_start(0UL) < 0)
  assert_true(jni_aaudio_pause(0UL) < 0)
  assert_true(jni_aaudio_resume(0UL) < 0)
  assert_true(jni_aaudio_flush(0UL) < 0)
  jni_aaudio_close(0UL)
  let samples : FixedArray[Float] = [0.0, 0.0]
  assert_true(jni_aaudio_push_f32(0UL, samples, 0, 1) < 0)
  assert_true(
    jni_aaudio_push_f32_bytes(0UL, b"\x00\x00\x00\x00\x00\x00\x00\x00", 0, 1) <
    0,
  )
  let clock : FixedArray[Int64] = FixedArray::make(6, 0L)
  assert_true(jni_aaudio_frame_clock(0UL, clock) < 0)
}

///|
extern "C" fn jni_aaudio_ring_self_test() -> Int32 = "jni_aaudio_ring_self_test"
