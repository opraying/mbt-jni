///|
test "AndroidxPreference exposes PreferenceManager and SwitchPreferenceCompat" {
  assert_eq(
    @AndroidxPreference.PreferenceManager::static_class_name(),
    Some(b"androidx/preference/PreferenceManager"),
  )
  assert_eq(
    @AndroidxPreference.SwitchPreferenceCompat::static_class_name(),
    Some(b"androidx/preference/SwitchPreferenceCompat"),
  )
}
