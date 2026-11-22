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
