///|
/// port-status: accepted
test "view ids are positive" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(@AndroidView.View::generate_view_id() > 0)
}

///|
/// port-status: smoke
test "perform_haptic_tap does not throw on a fresh View" {
  if !@JniHarness.on_device() {
    return
  }
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => assert_true(false)
    Some(obj) => {
      let view = @AndroidView.View::new(@AndroidContent.Context::from_jobject(obj))
      ignore(view.perform_haptic_tap())
    }
  }
}

///|
/// port-status: smoke
test "configure_edge_to_edge updates window chrome without throwing" {
  if !@JniHarness.on_device() {
    return
  }
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => assert_true(false)
    Some(obj) => {
      let get_window = @JniRuntime.lookup_member(
        b"android/app/Activity",
        b"getWindow",
        b"()Landroid/view/Window;",
        false,
      )
      match get_window.invoke_obj(obj, @JniRuntime.Args::make(0)) {
        None => assert_true(false)
        Some(win_obj) => {
          let win = @AndroidView.Window::from_jobject(win_obj)
          @AndroidView.configure_edge_to_edge(
            win,
            light_status_bar=true,
            light_nav_bar=false,
          )
          assert_eq(win.status_bar_color(), 0)
          assert_eq(win.navigation_bar_color(), 0)
          let view = @AndroidView.View::new(
            @AndroidContent.Context::from_jobject(obj),
          )
          let sub = view.apply_system_bar_padding()
          sub.cancel()
        }
      }
    }
  }
}
