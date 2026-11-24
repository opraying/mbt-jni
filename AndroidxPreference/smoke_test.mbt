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
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  let mut checks = 0
  try {
    ignore(@AndroidxPreference.PreferenceManager::default_preferences(ctx))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidxPreference.default_prefs_get_string(ctx, "k"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidxPreference.default_prefs_set_string(ctx, "k", "v")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 3)
}
