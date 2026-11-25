///|
test "JavaxCrypto HMAC, PBKDF2, and AES-GCM helpers fail safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let key = b"0123456789abcdef"
  let iv = b"0123456789ab"
  let msg = b"hello"
  let mut checks = 0
  try {
    ignore(@JavaxCrypto.hmac_sha1(key, msg))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.hmac_sha256(key, msg))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.hmac_sha384(key, msg))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.hmac_sha512(key, msg))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.pbkdf2_hmac_sha256("pw", b"salt", 1000, 256))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.aes_gcm_encrypt(key, iv, msg, aad=b"hdr"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaxCrypto.aes_gcm_decrypt(key, iv, msg, aad=b"hdr"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 7)
}
