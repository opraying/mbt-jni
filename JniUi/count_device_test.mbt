///|
fn ui_activity() -> @AndroidApp.Activity? {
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
fn sample(body : String) -> @JniUi.Node {
  @JniUi.column(
    "root",
    [@JniUi.text("title", key="title"), @JniUi.text(body, key="body")],
  )
}

///|
/// Debug builds only. Release compiles the counter out (`call_count` is -1).
test "changing one text costs at most three jni calls" {
  if !@JniHarness.on_device() {
    return
  }
  if @JniRuntime.call_count() < 0 {
    return
  }
  match ui_activity() {
    None => assert_true(false)
    Some(activity) => {
      let mounted = @JniUi.mount(activity, sample("one"))
      @JniRuntime.call_reset()
      mounted.rerender(sample("two"))
      let calls = @JniRuntime.call_count()
      println("jni-ui calls " + calls.to_string())
      assert_true(calls >= 1)
      assert_true(calls <= 3)
    }
  }
}
