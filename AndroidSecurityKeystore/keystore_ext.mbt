///|
fn jstring_array_1(
  s : String,
) -> @JniRuntime.JObjectArray[@JavaLang.JString] raise @JniRuntime.JniError {
  let jstr = match @JniRuntime.jstring(s) {
    Some(obj) => @JavaLang.JString::from_jobject(obj)
    None => raise @JniRuntime.Missing
  }
  match @JniRuntime.JObjectArray::from_array([Some(jstr)]) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
}

///|
/// Generate (or overwrite) a hardware-backed AES-256-GCM key in Android's
/// `"AndroidKeyStore"` provider under `key_alias`, returning it as `@JavaSecurity.Key`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn generate_aes256_gcm_key(
  key_alias : String,
  require_user_auth? : Bool = false,
) -> @JavaSecurity.Key raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let kg = match
    @JavaxCrypto.KeyGenerator::get_instance_string(
      KeyProperties_KEY_ALGORITHM_AES,
      "AndroidKeyStore",
    ) {
    Some(g) => g
    None => raise @JniRuntime.Missing
  }
  let purposes = KeyProperties_PURPOSE_ENCRYPT | KeyProperties_PURPOSE_DECRYPT
  let builder = KeyGenParameterSpec_Builder::new(key_alias, purposes)
  ignore(builder.set_block_modes(jstring_array_1(KeyProperties_BLOCK_MODE_GCM)))
  ignore(
    builder.set_encryption_paddings(
      jstring_array_1(KeyProperties_ENCRYPTION_PADDING_NONE),
    ),
  )
  ignore(builder.set_key_size(256))
  if require_user_auth {
    ignore(builder.set_user_authentication_required(true))
  }
  let spec = builder.build()
  @JniRuntime.check_jni()
  kg.init_algorithm_parameter_spec(spec)
  match kg.generate_key() {
    Some(secret) => {
      @JniRuntime.check_jni()
      secret.as_key()
    }
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
}
