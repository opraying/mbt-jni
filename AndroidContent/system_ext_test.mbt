///|
test "AndroidContent system helpers are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  assert_true(!@AndroidContent.has_vibrator(ctx))
  assert_true(!@AndroidContent.vibrate_one_shot(ctx, 20L))
  assert_true(
    !@AndroidContent.vibrate_predefined(
      ctx,
      @AndroidOs.VibrationEffect_EFFECT_CLICK,
    ),
  )
  assert_true(
    !@AndroidContent.share_text(
      ctx,
      "hello",
      subject="subj",
      chooser_title="Share",
    ),
  )
  assert_true(!@AndroidContent.is_watch_device(ctx))
  assert_true(!@AndroidContent.is_screen_round(ctx))

  let uri = @AndroidNet.Uri::from_jobject(@JniRuntime.null_object())
  let mut read_unavail = false
  ignore(@AndroidContent.read_uri_bytes(ctx, uri)) catch {
    e => read_unavail = e.is_unavailable()
  }
  assert_true(read_unavail)

  let mut write_unavail = false
  @AndroidContent.write_uri_bytes(ctx, uri, b"abc") catch {
    e => write_unavail = e.is_unavailable()
  }
  assert_true(write_unavail)

  let mut fd_unavail = false
  ignore(@AndroidContent.detach_uri_fd(ctx, uri)) catch {
    e => fd_unavail = e.is_unavailable()
  }
  assert_true(fd_unavail)
}
