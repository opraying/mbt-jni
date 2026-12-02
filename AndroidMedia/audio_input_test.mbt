///|
test "AudioInputStream facade raises unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  assert_true(!@AndroidMedia.audio_input_supported())
  let mut unavail = false
  ignore(@AndroidMedia.AudioInputStream::open()) catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
