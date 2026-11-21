///|
fn app_activity() -> @AndroidApp.Activity? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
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
  let title : Ref[String] = { val: "" }
  let done : Ref[Bool] = { val: false }
  @JniRuntime.run_on_main(fn() {
    match app_activity() {
      None => ()
      Some(activity) => {
        activity.set_title("mbt")
        match activity.get_title() {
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