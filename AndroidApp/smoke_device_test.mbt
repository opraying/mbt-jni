///|
fn app_activity() -> @AndroidApp.Activity? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidApp.Activity::from_jobject(obj))
  }
}

///|
/// port-status: accepted
test "activity title round trip" {
  if !@JniHarness.on_device() {
    return
  }
  // `setTitle` updates the window decor, so it must run on the main thread
  // (from the test thread it intermittently threw CalledFromWrongThreadException).
  let title : Ref[String] = { val: "", }
  let done : Ref[Bool] = { val: false, }
  @JniRuntime.dispatch_main(fn() {
    match app_activity() {
      None => ()
      Some(activity) => {
        activity.set_title("mbt")
        match activity.title() {
          None => ()
          Some(t) => title.val = t.to_string_()
        }
      }
    }
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 250 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_true(done.val)
  assert_eq(title.val, "mbt")
}

///|
/// port-status: smoke
test "fluent builders and non-null pins chain without Option" {
  if !@JniHarness.on_device() {
    return
  }
  let activity = match app_activity() {
    None => {
      assert_true(false)
      return
    }
    Some(a) => a
  }
  // `SharedPreferences.Editor` setters return the editor itself.
  let prefs = activity.get_shared_preferences("mbt-idiom", 0)
  assert_true(
    prefs
    .edit()
    .clear()
    .put_int("n", 3)
    .put_string("s", Some("x"))
    .put_boolean("b", true)
    .commit(),
  )
  assert_eq(prefs.get_int("n", 0), 3)
  assert_eq(prefs.get_string("s", None), Some("x"))
  assert_true(prefs.get_boolean("b", false))
  assert_true(activity.package_name().length() > 0)
  let values = @AndroidContent.ContentValues::new()
  values.put("k", "v")
  assert_eq(values.get_as_string("k"), Some("v"))
  // Dialogs need the main looper.
  let title : Ref[String] = { val: "", }
  let done : Ref[Bool] = { val: false, }
  @JniRuntime.dispatch_main(fn() {
    let dialog = @AndroidApp.AlertDialog_Builder::new(activity)
      .set_title("t")
      .set_message("m")
      .set_cancelable(false)
      .create()
    let inflater = @AndroidView.LayoutInflater::from(activity)
    title.val = if inflater.context() is None { "" } else { "ok" }
    dialog.dismiss()
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 250 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_true(done.val)
  assert_eq(title.val, "ok")
}
