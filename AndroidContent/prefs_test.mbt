///|
test "prefs helpers raise unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  let mut checks = 0
  try {
    ignore(@AndroidContent.prefs_get_string(ctx, "k"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidContent.prefs_set_string(ctx, "k", "v")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidContent.prefs_get_int(ctx, "k"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidContent.prefs_set_int(ctx, "k", 42)
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidContent.prefs_get_long(ctx, "k"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidContent.prefs_set_long(ctx, "k", 42L)
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidContent.prefs_get_bool(ctx, "k"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidContent.prefs_set_bool(ctx, "k", true)
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidContent.prefs_remove(ctx, "k")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  let prefs = @AndroidContent.SharedPreferences::from_jobject(@JniRuntime.null_object())
  try {
    prefs.edit_with(fn(ed) { ignore(ed.put_string("k", Some("v"))) })
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 10)
}
