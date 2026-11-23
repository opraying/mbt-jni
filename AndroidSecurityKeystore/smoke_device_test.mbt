///|
/// port-status: smoke
test "AndroidKeyStore AES-256-GCM key generation and lookup" {
  if !@JniHarness.on_device() {
    return
  }
  let key_alias = "opraying.jni.smoke.aes256gcm"
  let key = @AndroidSecurityKeystore.generate_aes256_gcm_key(key_alias)
  assert_eq(key.algorithm(), Some("AES"))
  let ks = match @JavaSecurity.KeyStore::get_instance("AndroidKeyStore") {
    Some(s) => s
    None => abort("missing AndroidKeyStore")
  }
  ks.load_input_stream_array_char(
    @JniRuntime.null_object(),
    @JniRuntime.JCharArray::from_jobject(@JniRuntime.null_object()),
  )
  assert_true(ks.contains_alias(key_alias))
  ks.delete_entry(key_alias)
}

///|
/// port-status: smoke
test "AndroidKeyStore aes256_gcm_encrypt and aes256_gcm_decrypt roundtrip" {
  if !@JniHarness.on_device() {
    return
  }
  let key_alias = "opraying.jni.smoke.aes256gcm.seal"
  let ks = match @JavaSecurity.KeyStore::get_instance("AndroidKeyStore") {
    Some(s) => s
    None => abort("missing AndroidKeyStore")
  }
  ks.load_input_stream_array_char(
    @JniRuntime.null_object(),
    @JniRuntime.JCharArray::from_jobject(@JniRuntime.null_object()),
  )
  if ks.contains_alias(key_alias) {
    ks.delete_entry(key_alias)
  }
  let plaintext = b"wave18-keystore-secret"
  let ciphertext = @AndroidSecurityKeystore.aes256_gcm_encrypt(
    key_alias,
    plaintext,
  )
  assert_true(ciphertext.length() >= 12 + plaintext.length() + 16)
  let opened = @AndroidSecurityKeystore.aes256_gcm_decrypt(
    key_alias,
    ciphertext,
  )
  assert_eq(opened, plaintext)
  ks.delete_entry(key_alias)
}
