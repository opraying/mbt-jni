///|
extern "C" fn jni_aaudio_input_ring_self_test() -> Int32 = "jni_aaudio_input_ring_self_test"

///|
test "AAudioInputStream lock-free SPSC capture ring C self-test passes" {
  assert_eq(jni_aaudio_input_ring_self_test(), 1)
}

///|
test "AAudioInputStream raises unavailable on host and validates open params" {
  if @JniRuntime.is_android() {
    return
  }
  let mut unavail_default = false
  ignore(@JniRuntime.AAudioInputStream::open()) catch {
    e => {
      unavail_default = e.is_unavailable()
      assert_eq(e.domain(), "jni")
      assert_eq(e.message(), "unavailable")
    }
  }
  assert_true(unavail_default)

  let mut unavail_custom = false
  ignore(
    @JniRuntime.AAudioInputStream::open(
      sample_rate=16000,
      channels=2,
      ring_capacity_frames=4096,
      low_latency=false,
      input_preset=6,
    ),
  ) catch {
    e => unavail_custom = e.is_unavailable()
  }
  assert_true(unavail_custom)
}
