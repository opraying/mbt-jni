///|
test "KeyProperties constants match Android KeyStore contract" {
  assert_eq(@AndroidSecurityKeystore.KeyProperties_KEY_ALGORITHM_AES, "AES")
  assert_eq(@AndroidSecurityKeystore.KeyProperties_BLOCK_MODE_GCM, "GCM")
  assert_eq(
    @AndroidSecurityKeystore.KeyProperties_ENCRYPTION_PADDING_NONE,
    "NoPadding",
  )
  assert_eq(@AndroidSecurityKeystore.KeyProperties_PURPOSE_ENCRYPT, 1)
  assert_eq(@AndroidSecurityKeystore.KeyProperties_PURPOSE_DECRYPT, 2)
}

///|
test "generate_aes256_gcm_key raises unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut failed_unavailable = false
  try {
    ignore(@AndroidSecurityKeystore.generate_aes256_gcm_key("holt.test.aes"))
  } catch {
    e => failed_unavailable = e.is_unavailable()
  }
  assert_true(failed_unavailable)
}
