///|
test "AndroidNfc host probes return false safely" {
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  assert_true(!@AndroidNfc.is_nfc_supported(ctx))
  assert_true(!@AndroidNfc.is_nfc_enabled(ctx))
}

///|
test "AndroidNfc record and message builders raise unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut uri_unavail = false
  ignore(@AndroidNfc.make_uri_ndef_record("https://example.com")) catch {
    e => uri_unavail = e.is_unavailable()
  }
  assert_true(uri_unavail)

  let mut text_unavail = false
  ignore(@AndroidNfc.make_text_ndef_record("en", "hello nfc")) catch {
    e => text_unavail = e.is_unavailable()
  }
  assert_true(text_unavail)

  let dummy_rec = @AndroidNfc.NdefRecord::from_jobject(
    @JniRuntime.null_object(),
  )
  let mut msg_unavail = false
  ignore(@AndroidNfc.make_ndef_message([dummy_rec][:])) catch {
    e => msg_unavail = e.is_unavailable()
  }
  assert_true(msg_unavail)
}
