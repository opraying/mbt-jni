///|
/// - **Overlay**: builder-values

///|
/// Generate `len` cryptographically strong random bytes via `java.security.SecureRandom`.
pub fn random_bytes(len : Int32) -> Bytes raise @JniRuntime.JniError {
  if len < 0 {
    raise @JniRuntime.Missing
  }
  if len == 0 {
    return b""
  }
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let buf = match @JniRuntime.JByteArray::make(len) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
  let sr = SecureRandom::new()
  sr.next_bytes(buf)
  @JniRuntime.check_jni()
  buf.to_bytes()
}

///|
fn digest_bytes(
  algorithm : String,
  data : Bytes,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let md = MessageDigest::get_instance(algorithm)
  let input = match @JniRuntime.JByteArray::from_bytes(data) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
  let out = md.digest_array_byte(input)
  @JniRuntime.check_jni()
  out.to_bytes()
}

///|
/// Compute the SHA-1 digest of `data` via `java.security.MessageDigest`.
pub fn sha1(data : Bytes) -> Bytes raise @JniRuntime.JniError {
  digest_bytes("SHA-1", data)
}

///|
/// Compute the SHA-256 digest of `data` via `java.security.MessageDigest`.
pub fn sha256(data : Bytes) -> Bytes raise @JniRuntime.JniError {
  digest_bytes("SHA-256", data)
}

///|
/// Compute the SHA-384 digest of `data` via `java.security.MessageDigest`.
pub fn sha384(data : Bytes) -> Bytes raise @JniRuntime.JniError {
  digest_bytes("SHA-384", data)
}

///|
/// Compute the SHA-512 digest of `data` via `java.security.MessageDigest`.
pub fn sha512(data : Bytes) -> Bytes raise @JniRuntime.JniError {
  digest_bytes("SHA-512", data)
}
