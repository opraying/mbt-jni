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

  let (meta_name, meta_size) = @AndroidContent.query_uri_meta(ctx, uri)
  assert_eq(meta_name, None)
  assert_eq(meta_size, None)
  assert_eq(@AndroidContent.query_uri_is_dir(ctx, uri), None)

  assert_eq(@AndroidContent.read_uri_range(ctx, uri, 0L, 0), b"")
  assert_eq(@AndroidContent.read_uri_range(ctx, uri, 8L, 0), b"")
  assert_eq(@AndroidContent.read_uri_range(ctx, uri, 0L, -4), b"")
  assert_eq(@AndroidContent.read_uri_range(ctx, uri, -1L, 16), b"")

  let mut range_unavail = false
  ignore(@AndroidContent.read_uri_range(ctx, uri, 0L, 16)) catch {
    e => range_unavail = e.is_unavailable()
  }
  assert_true(range_unavail)

  let mut seek_range_unavail = false
  ignore(@AndroidContent.read_uri_range(ctx, uri, 128L, 16)) catch {
    e => seek_range_unavail = e.is_unavailable()
  }
  assert_true(seek_range_unavail)
}
