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

///|
test "aes256_gcm_encrypt and aes256_gcm_decrypt raise unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut enc_unavailable = false
  try {
    ignore(@AndroidSecurityKeystore.aes256_gcm_encrypt("holt.test.seal", b"hi"))
  } catch {
    e => enc_unavailable = e.is_unavailable()
  }
  assert_true(enc_unavailable)

  let mut dec_unavailable = false
  try {
    ignore(
      @AndroidSecurityKeystore.aes256_gcm_decrypt(
        "holt.test.seal",
        b"0123456789ab",
      ),
    )
  } catch {
    e => dec_unavailable = e.is_unavailable()
  }
  assert_true(dec_unavailable)
}
