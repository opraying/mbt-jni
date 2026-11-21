///|
/// The AppCompat host from examples/device-test/androidx (started on first use).
fn ax_host() -> @JniRuntime.JObject? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/AxActivity",
    b"launch",
    b"()Landroidx/appcompat/app/AppCompatActivity;",
    true,
  )
  target.invoke_static_obj(@JniRuntime.Args::make(0))
}

///|
/// Run `body` on the main looper and wait for it (views and lifecycle
/// state are main-thread only).
fn on_main(body : () -> Unit) -> Bool raise {
  let done : Ref[Bool] = { val: false }
  @JniRuntime.run_on_main(fn() {
    body()
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  done.val
}

///|
/// port-status: smoke
test "AppCompatActivity hosts a Material theme and a fragment manager" {
  if !@JniHarness.on_device() {
    return
  }
  let activity = match ax_host() {
    None => {
      assert_true(false)
      return
    }
    Some(obj) => @AndroidxAppcompatApp.AppCompatActivity::from_jobject(obj)
  }
  let title : Ref[String] = { val: "" }
  let bar : Ref[Bool] = { val: true }
  let resumed : Ref[Bool] = { val: false }
  let fragments : Ref[Int] = { val: -1 }
  let ok = on_main(fn() {
    // Theme.MaterialComponents.Light.NoActionBar: no support action bar.
    bar.val = activity.get_support_action_bar() is Some(_)
    activity.set_title("ax")
    title.val = match activity.get_title() {
      Some(t) => t.to_string_()
      None => ""
    }
    let state = activity.get_lifecycle().get_current_state()
    resumed.val = state.is_at_least(@AndroidxLifecycle.Lifecycle_State::get_resumed())
    let manager = activity.get_support_fragment_manager()
    fragments.val = if manager.is_destroyed() { -2 } else { manager.get_fragments().size() }
    ignore(activity.get_delegate())
  })
  assert_true(ok)
  assert_true(!bar.val)
  assert_eq(title.val, "ax")
  assert_true(resumed.val)
  assert_eq(fragments.val, 0)
}