///|
/// - **Overlay**: builder-values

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
  require_user_auth~ : Bool = false,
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

///|
fn load_android_keystore() -> @JavaSecurity.KeyStore raise @JniRuntime.JniError {
  let ks = match @JavaSecurity.KeyStore::get_instance("AndroidKeyStore") {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  ks.load_input_stream_array_char(
    @JniRuntime.null_object(),
    @JniRuntime.JCharArray::from_jobject(@JniRuntime.null_object()),
  )
  ks
}

///|
fn get_aes256_gcm_key(
  key_alias : String,
  create_if_missing : Bool,
) -> @JavaSecurity.Key raise @JniRuntime.JniError {
  let ks = load_android_keystore()
  if ks.contains_alias(key_alias) {
    let null_pw = @JniRuntime.JCharArray::from_jobject(
      @JniRuntime.null_object(),
    )
    match ks.get_key(key_alias, null_pw) {
      Some(k) => k
      None => raise @JniRuntime.Missing
    }
  } else if create_if_missing {
    generate_aes256_gcm_key(key_alias)
  } else {
    raise @JniRuntime.Missing
  }
}

///|
fn bytes_to_jbyte_array(
  data : Bytes,
) -> @JniRuntime.JByteArray raise @JniRuntime.JniError {
  match @JniRuntime.JByteArray::from_bytes(data) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
}

///|
/// Encrypt `plaintext` with an AES-256-GCM key stored in `"AndroidKeyStore"`
/// under `key_alias` (auto-creating the key if missing), prepending the 12-byte
/// Keystore-generated IV to the returned ciphertext+tag bytes.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn aes256_gcm_encrypt(
  key_alias : String,
  plaintext : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let key = get_aes256_gcm_key(key_alias, true)
  let cipher = match @JavaxCrypto.Cipher::get_instance("AES/GCM/NoPadding") {
    Some(c) => c
    None => raise @JniRuntime.Missing
  }
  cipher.init(@JavaxCrypto.Cipher_ENCRYPT_MODE, key)
  let iv = match cipher.iv() {
    Some(arr) => arr.to_bytes()
    None => raise @JniRuntime.Missing
  }
  if iv.length() != 12 {
    raise @JniRuntime.Missing
  }
  let pt_arr = bytes_to_jbyte_array(plaintext)
  let ct = match cipher.do_final_array_byte(pt_arr) {
    Some(arr) => arr.to_bytes()
    None => raise @JniRuntime.Missing
  }
  Bytes::makei(12 + ct.length(), fn(i) {
    if i < 12 {
      iv[i]
    } else {
      ct[i - 12]
    }
  })
}

///|
/// Decrypt `iv_and_ciphertext` (12-byte IV followed by ciphertext+tag) using the
/// AES-256-GCM key stored in `"AndroidKeyStore"` under `key_alias`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn aes256_gcm_decrypt(
  key_alias : String,
  iv_and_ciphertext : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if iv_and_ciphertext.length() < 12 {
    raise @JniRuntime.Missing
  }
  let key = get_aes256_gcm_key(key_alias, false)
  let iv = Bytes::makei(12, fn(i) { iv_and_ciphertext[i] })
  let iv_arr = bytes_to_jbyte_array(iv)
  let gcm_spec = @JavaxCryptoSpec.GCMParameterSpec::new(128, iv_arr)
  let cipher = match @JavaxCrypto.Cipher::get_instance("AES/GCM/NoPadding") {
    Some(c) => c
    None => raise @JniRuntime.Missing
  }
  cipher.init_algorithm_parameter_spec(
    @JavaxCrypto.Cipher_DECRYPT_MODE,
    key,
    gcm_spec,
  )
  let ct = Bytes::makei(iv_and_ciphertext.length() - 12, fn(i) {
    iv_and_ciphertext[12 + i]
  })
  let ct_arr = bytes_to_jbyte_array(ct)
  match cipher.do_final_array_byte(ct_arr) {
    Some(arr) => arr.to_bytes()
    None => raise @JniRuntime.Missing
  }
}
