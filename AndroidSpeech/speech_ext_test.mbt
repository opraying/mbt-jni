///|
test "AndroidSpeech host availability probe returns false safely" {
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  assert_true(!@AndroidSpeech.is_speech_recognition_available(ctx))
}

///|
test "AndroidSpeech make_recognizer_intent raises unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut unavail = false
  ignore(
    @AndroidSpeech.make_recognizer_intent(
      language="en-US",
      prompt="Speak now",
      partial_results=true,
      max_results=3,
      prefer_offline=true,
    ),
  ) catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
