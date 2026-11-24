///|
test "AndroidxBiometric exposes BiometricManager, BiometricPrompt, and subclass stub" {
  assert_eq(
    @AndroidxBiometric.BiometricManager::static_class_name(),
    Some(b"androidx/biometric/BiometricManager"),
  )
  assert_eq(
    @AndroidxBiometric.BiometricPrompt::static_class_name(),
    Some(b"androidx/biometric/BiometricPrompt"),
  )
  assert_eq(
    @AndroidxBiometric.BiometricPrompt_AuthenticationCallback::impl_class_name(),
    "mbt.sub.androidx.biometric.BiometricPrompt$AuthenticationCallback",
  )
}
