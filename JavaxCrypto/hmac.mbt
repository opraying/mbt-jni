///|
/// - **Overlay**: builder-values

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
fn hmac_digest(
  algorithm : String,
  key : Bytes,
  data : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let mac = match Mac::get_instance(algorithm) {
    Some(m) => m
    None => raise @JniRuntime.Missing
  }
  let key_arr = bytes_to_jbyte_array(key)
  let spec = @JavaxCryptoSpec.SecretKeySpec::new(key_arr, algorithm)
  @JniRuntime.check_jni()
  mac.init(spec)
  let data_arr = bytes_to_jbyte_array(data)
  let out = mac.do_final_array_byte(data_arr)
  @JniRuntime.check_jni()
  match out {
    Some(arr) => arr.to_bytes()
    None => raise @JniRuntime.Missing
  }
}

///|
/// Compute the HMAC-SHA1 tag of `data` using `key`.
pub fn hmac_sha1(key : Bytes, data : Bytes) -> Bytes raise @JniRuntime.JniError {
  hmac_digest("HmacSHA1", key, data)
}

///|
/// Compute the HMAC-SHA256 tag of `data` using `key`.
pub fn hmac_sha256(
  key : Bytes,
  data : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  hmac_digest("HmacSHA256", key, data)
}

///|
/// Compute the HMAC-SHA384 tag of `data` using `key`.
pub fn hmac_sha384(
  key : Bytes,
  data : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  hmac_digest("HmacSHA384", key, data)
}

///|
/// Compute the HMAC-SHA512 tag of `data` using `key`.
pub fn hmac_sha512(
  key : Bytes,
  data : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  hmac_digest("HmacSHA512", key, data)
}

///|
/// Derive a `key_bits`-bit key using PBKDF2-HMAC-SHA256.
pub fn pbkdf2_hmac_sha256(
  password : String,
  salt : Bytes,
  iterations : Int,
  key_bits : Int,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let factory = match SecretKeyFactory::get_instance("PBKDF2WithHmacSHA256") {
    Some(f) => f
    None => raise @JniRuntime.Missing
  }
  let pw_units = FixedArray::makei(password.length(), fn(i) { password[i] })
  let pw_arr = match @JniRuntime.JCharArray::from_array(pw_units) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
  let salt_arr = bytes_to_jbyte_array(salt)
  let spec = @JavaxCryptoSpec.PBEKeySpec::new_array_byte_int_int(
    pw_arr,
    salt_arr,
    iterations,
    key_bits,
  )
  @JniRuntime.check_jni()
  let secret = match factory.generate_secret(spec) {
    Some(k) => k
    None => {
      spec.clear_password()
      raise @JniRuntime.Missing
    }
  }
  spec.clear_password()
  match secret.encoded() {
    Some(arr) => arr.to_bytes()
    None => raise @JniRuntime.Missing
  }
}

///|
fn aes_gcm_crypt(
  mode : Int,
  key : Bytes,
  iv : Bytes,
  input : Bytes,
  aad : Bytes,
  tag_bits : Int,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let cipher = match Cipher::get_instance("AES/GCM/NoPadding") {
    Some(c) => c
    None => raise @JniRuntime.Missing
  }
  let key_arr = bytes_to_jbyte_array(key)
  let iv_arr = bytes_to_jbyte_array(iv)
  let key_spec = @JavaxCryptoSpec.SecretKeySpec::new(key_arr, "AES")
  let gcm_spec = @JavaxCryptoSpec.GCMParameterSpec::new(tag_bits, iv_arr)
  @JniRuntime.check_jni()
  cipher.init_algorithm_parameter_spec(mode, key_spec, gcm_spec)
  if aad.length() > 0 {
    let aad_arr = bytes_to_jbyte_array(aad)
    cipher.update_aad_array_byte(aad_arr)
    @JniRuntime.check_jni()
  }
  let in_arr = bytes_to_jbyte_array(input)
  match cipher.do_final_array_byte(in_arr) {
    Some(out) => out.to_bytes()
    None => raise @JniRuntime.Missing
  }
}

///|
/// Encrypt `plaintext` with AES-GCM (`AES/GCM/NoPadding`), returning ciphertext + tag.
pub fn aes_gcm_encrypt(
  key : Bytes,
  iv : Bytes,
  plaintext : Bytes,
  aad? : Bytes = b"",
  tag_bits? : Int = 128,
) -> Bytes raise @JniRuntime.JniError {
  aes_gcm_crypt(Cipher_ENCRYPT_MODE, key, iv, plaintext, aad, tag_bits)
}

///|
/// Decrypt `ciphertext_and_tag` with AES-GCM (`AES/GCM/NoPadding`), returning plaintext.
pub fn aes_gcm_decrypt(
  key : Bytes,
  iv : Bytes,
  ciphertext_and_tag : Bytes,
  aad? : Bytes = b"",
  tag_bits? : Int = 128,
) -> Bytes raise @JniRuntime.JniError {
  aes_gcm_crypt(
    Cipher_DECRYPT_MODE,
    key,
    iv,
    ciphertext_and_tag,
    aad,
    tag_bits,
  )
}
