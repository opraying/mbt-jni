///|
test "AndroidxSecurityCrypto exposes MasterKey and EncryptedSharedPreferences" {
  assert_eq(
    @AndroidxSecurityCrypto.MasterKey::static_class_name(),
    Some(b"androidx/security/crypto/MasterKey"),
  )
  assert_eq(
    @AndroidxSecurityCrypto.EncryptedSharedPreferences::static_class_name(),
    Some(b"androidx/security/crypto/EncryptedSharedPreferences"),
  )
}
