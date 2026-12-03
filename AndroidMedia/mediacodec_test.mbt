///|
test "AndroidMedia MediaCodecStream host guards" {
  if @JniRuntime.is_android() {
    return
  }
  assert_true(!@AndroidMedia.native_mediacodec_supported())
  let mut unavail = false
  ignore(@AndroidMedia.MediaCodecStream::create_decoder("video/avc")) catch {
    e => unavail = e.is_unavailable()
  }
  assert_true(unavail)
}
