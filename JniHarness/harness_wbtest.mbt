///|
test "JniHarness host stubs run cleanly under sanitizers" {
  assert_true(!on_device())
  let t0 = now_ns()
  sleep_ms(1)
  let t1 = now_ns()
  assert_true(t1 >= t0)
  assert_true(!is_main_looper())
}
