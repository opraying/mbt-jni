///|
test "NativeMediaCodec value types and host unavailable guards" {
  let f1 : @JniRuntime.VideoFormatInfo = {
    width: 1920,
    height: 1080,
    stride: 1920,
    slice_height: 1088,
    color_format: 21,
  }
  let f2 : @JniRuntime.VideoFormatInfo = {
    width: 1920,
    height: 1080,
    stride: 1920,
    slice_height: 1088,
    color_format: 21,
  }
  assert_eq(f1, f2)
  assert_true(f1.to_string().contains("1920"))
  assert_true(f1.to_repr().to_string().contains("VideoFormatInfo"))

  let o1 = @JniRuntime.CodecOutput::Buffer(
    index=0,
    offset=0,
    size=4096,
    presentation_time_us=33333L,
    flags=1,
  )
  assert_eq(o1, o1)
  assert_true(o1 != @JniRuntime.CodecOutput::TryAgainLater)
  assert_true(o1.to_string().contains("4096"))
  assert_true(
    @JniRuntime.CodecOutput::FormatChanged
    .to_repr()
    .to_string()
    .contains("CodecOutput"),
  )

  if @JniRuntime.is_android() {
    return
  }
  assert_true(!@JniRuntime.mediacodec_supported())
  let mut dec_unavail = false
  ignore(@JniRuntime.NativeMediaCodec::create_decoder("video/avc")) catch {
    e => dec_unavail = e.is_unavailable()
  }
  assert_true(dec_unavail)
  let mut enc_unavail = false
  ignore(@JniRuntime.NativeMediaCodec::create_encoder("video/avc")) catch {
    e => enc_unavail = e.is_unavailable()
  }
  assert_true(enc_unavail)
}
