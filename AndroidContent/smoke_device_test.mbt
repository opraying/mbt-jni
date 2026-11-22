///|
fn content_context() -> @AndroidContent.Context? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidContent.Context::from_jobject(obj))
  }
}

///|
/// port-status: accepted
test "intent stores an action" {
  if !@JniHarness.on_device() {
    return
  }
  let intent = @AndroidContent.Intent::new_string("android.intent.action.VIEW")
  assert_eq(intent.action(), Some("android.intent.action.VIEW"))
}

///|
/// port-status: smoke
test "SharedPreferences KV helpers round-trip and remove" {
  if !@JniHarness.on_device() {
    return
  }
  match content_context() {
    None => assert_true(false)
    Some(ctx) => {
      @AndroidContent.prefs_set_string(ctx, "w12_str", "hello")
      assert_eq(@AndroidContent.prefs_get_string(ctx, "w12_str"), Some("hello"))
      @AndroidContent.prefs_set_int(ctx, "w12_int", 42)
      assert_eq(@AndroidContent.prefs_get_int(ctx, "w12_int"), 42)
      @AndroidContent.prefs_set_long(ctx, "w12_long", 9000000000L)
      assert_eq(@AndroidContent.prefs_get_long(ctx, "w12_long"), 9000000000L)
      @AndroidContent.prefs_set_bool(ctx, "w12_bool", true)
      assert_eq(@AndroidContent.prefs_get_bool(ctx, "w12_bool"), true)
      @AndroidContent.prefs_remove(ctx, "w12_str")
      assert_eq(
        @AndroidContent.prefs_get_string(ctx, "w12_str", default=Some("dflt")),
        Some("dflt"),
      )
      @AndroidContent.prefs_remove(ctx, "w12_int")
      @AndroidContent.prefs_remove(ctx, "w12_long")
      @AndroidContent.prefs_remove(ctx, "w12_bool")
    }
  }
}
