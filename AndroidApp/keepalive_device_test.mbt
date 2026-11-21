///|
fn keepalive_activity() -> @AndroidApp.Activity? {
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
/// A fresh `jstring` on every call. At release, `ignore(held)` after
/// `set_obj` is not a use, so the global ref can die before the call.
test "fresh string arguments stay live" {
  if !@JniHarness.on_device() {
    return
  }
  match keepalive_activity() {
    None => assert_true(false)
    Some(activity) => {
      let mut i = 0
      while i < 2000 {
        let name = "k" + i.to_string()
        match activity.get_shared_preferences(name, 0) {
          None => assert_true(false)
          Some(prefs) => {
            match prefs.get_string("missing", Some("d")) {
              None => assert_true(false)
              Some(text) => assert_eq(text, "d")
            }
          }
        }
        i = i + 1
      }
    }
  }
}
