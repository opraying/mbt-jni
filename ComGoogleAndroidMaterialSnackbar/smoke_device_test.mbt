///|
fn harness_activity() -> @AndroidApp.Activity? {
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
/// The AppCompat host: the manifest names the generated stub
/// `mbt.sub.androidx.appcompat.app.AppCompatActivity`; its lifecycle hooks
/// are implemented here in MoonBit.
priv struct AxHost {
  resumed : Ref[Bool]
}

///|
impl @AndroidxAppcompatApp.AppCompatActivityImpl for AxHost with fn on_resume(
  self,
  host,
) {
  ax_current.val = Some(@JniRuntime.JWeak::new(host.as_jobject()))
  self.resumed.val = true
}

///|
let ax_current : Ref[@JniRuntime.JWeak?] = { val: None, }

///|
let ax_resumed : Ref[Bool] = { val: false, }

///|
let ax_started : Ref[Bool] = { val: false, }

///|
/// Start the host on first use and wait (off the main thread) until resumed.
fn ax_host() -> @AndroidxAppcompatApp.AppCompatActivity? raise {
  if !ax_started.val {
    ax_started.val = true
    @AndroidxAppcompatApp.AppCompatActivity::register_impl_factory(_ => {
      (
        AxHost::{ resumed: ax_resumed, } :
        &@AndroidxAppcompatApp.AppCompatActivityImpl)
    })
    let from = match harness_activity() {
      None => return None
      Some(a) => a
    }
    let class_ = match
      from
      .class_loader()
      .load_class(@AndroidxAppcompatApp.AppCompatActivity::impl_class_name()) {
      None => return None
      Some(c) => c
    }
    from.start_activity(@AndroidContent.Intent::new_context_class(from, class_))
  }
  let mut spins = 0
  while !ax_resumed.val && spins < 1000 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  match ax_current.val {
    None => None
    Some(weak) =>
      match weak.upgrade() {
        None => None
        Some(obj) =>
          Some(@AndroidxAppcompatApp.AppCompatActivity::from_jobject(obj))
      }
  }
}

///|
/// Run `body` on the main looper and wait for it (views and lifecycle
/// state are main-thread only). A raise in `body` fails the test.
fn on_main(body : () -> Unit raise) -> Bool raise {
  let done : Ref[Bool] = { val: false, }
  let failed : Ref[String] = { val: "", }
  @JniRuntime.dispatch_main(fn() {
    body() catch {
      e => failed.val = e.to_string()
    }
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, "")
  done.val
}

///|
/// A MoonBit action listener for the snackbar.
priv struct Undo {
  clicks : Ref[Int32]
}

///|
impl @AndroidView.View_OnClickListenerImpl for Undo with fn on_click(
  self,
  _host,
  _view,
) {
  self.clicks.val = self.clicks.val + 1
}

///|
/// port-status: smoke
test "Snackbar shows over the host and runs a MoonBit action" {
  if !@JniHarness.on_device() {
    return
  }
  let activity = match ax_host() {
    None => {
      assert_true(false)
      return
    }
    Some(a) => a
  }
  let undo = Undo::{ clicks: { val: 0, }, }
  let bar : Ref[@ComGoogleAndroidMaterialSnackbar.Snackbar?] = { val: None, }
  let queued : Ref[Bool] = { val: false, }
  let ok = on_main(fn() raise {
    let content = match activity.find_view_by_id(0x01020002) {
      Some(v) => v
      None => raise @JniRuntime.JniError::Missing
    }
    // LENGTH_INDEFINITE: stays until dismissed.
    let snack = @ComGoogleAndroidMaterialSnackbar.Snackbar::make(
      content, "Saved", -2,
    )
    ignore(
      snack.set_action(
        "Undo",
        Some(@AndroidView.View_OnClickListener::from_impl(undo)),
      ),
    )
    snack.show()
    queued.val = snack.is_shown_or_queued()
    bar.val = Some(snack)
  })
  assert_true(ok)
  assert_true(queued.val)
  let snack = bar.val.unwrap()
  let shown : Ref[Bool] = { val: false, }
  let mut spins = 0
  while !shown.val && spins < 100 {
    ignore(on_main(fn() { shown.val = snack.is_shown() }))
    if !shown.val {
      @JniHarness.sleep_ms(50)
    }
    spins = spins + 1
  }
  assert_true(shown.val)
  // Tap the action button (snackbar_action): the MoonBit listener runs and
  // the snackbar dismisses itself.
  let ok2 = on_main(fn() raise {
    let id = activity
      .resources()
      .get_identifier("snackbar_action", "id", activity.package_name())
    match snack.view().find_view_by_id(id) {
      Some(action) => ignore(action.perform_click())
      None => raise @JniRuntime.JniError::Missing
    }
  })
  assert_true(ok2)
  assert_eq(undo.clicks.val, 1)
  let gone : Ref[Bool] = { val: false, }
  spins = 0
  while !gone.val && spins < 100 {
    ignore(on_main(fn() { gone.val = !snack.is_shown_or_queued() }))
    if !gone.val {
      @JniHarness.sleep_ms(50)
    }
    spins = spins + 1
  }
  assert_true(gone.val)
}
