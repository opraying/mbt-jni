///|
test "pthread find_class sees the app class" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(
    @JniHarness.find_app_class_from_thread(
      b"research/mbt/testharness/MainActivity",
    ),
  )
}
