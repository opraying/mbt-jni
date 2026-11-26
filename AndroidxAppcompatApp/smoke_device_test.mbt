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
    Some(a) => a
  }
  let title : Ref[String] = { val: "", }
  let bar : Ref[Bool] = { val: true, }
  let resumed : Ref[Bool] = { val: false, }
  let fragments : Ref[Int32] = { val: -1, }
  let ok = on_main(fn() {
    // Theme.MaterialComponents.Light.NoActionBar: no support action bar.
    bar.val = activity.support_action_bar() is Some(_)
    activity.set_title("ax")
    title.val = match activity.title() {
      Some(t) => t.to_string_()
      None => ""
    }
    let state = activity.lifecycle().current_state()
    resumed.val = state.is_at_least(
      @AndroidxLifecycle.Lifecycle_State::get_resumed(),
    )
    let manager = activity.support_fragment_manager()
    fragments.val = if manager.is_destroyed() {
      -2
    } else {
      manager.fragments().size()
    }
    ignore(activity.delegate())
  })
  assert_true(ok)
  assert_true(!bar.val)
  assert_eq(title.val, "ax")
  assert_true(resumed.val)
  assert_eq(fragments.val, 0)
}

///|
/// A MoonBit `Fragment` (generated stub `mbt.sub.androidx.fragment.app.Fragment`).
priv struct Panel {
  created : Ref[Int32]
  destroyed : Ref[Int32]
}

///|
impl @AndroidxFragmentApp.FragmentImpl for Panel with fn on_create_view(
  _self,
  host,
  _inflater,
  _container,
  _state,
) {
  let label = @AndroidWidget.TextView::new(host.require_context())
  label.set_text("panel")
  Some(label.as_view())
}

///|
impl @AndroidxFragmentApp.FragmentImpl for Panel with fn on_view_created(
  self,
  _host,
  view,
  _state,
) {
  if view is Some(_) {
    self.created.val = self.created.val + 1
  }
}

///|
impl @AndroidxFragmentApp.FragmentImpl for Panel with fn on_destroy_view(
  self,
  _host,
) {
  self.destroyed.val = self.destroyed.val + 1
}

///|
/// port-status: subclass
test "a MoonBit Fragment attaches to the AppCompat host and detaches" {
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
  let panel = Panel::{ created: { val: 0, }, destroyed: { val: 0, }, }
  let added : Ref[Bool] = { val: false, }
  let has_view : Ref[Bool] = { val: false, }
  let ok = on_main(fn() raise {
    let fragment = @AndroidxFragmentApp.Fragment::from_impl(panel)
    let manager = activity.support_fragment_manager()
    // android.R.id.content
    manager
    .begin_transaction()
    .add_int_fragment(0x01020002, fragment)
    .commit_now()
    added.val = fragment.is_added()
    has_view.val = fragment.view() is Some(_)
    manager.begin_transaction().remove(fragment).commit_now()
  })
  assert_true(ok)
  assert_true(added.val)
  assert_true(has_view.val)
  assert_eq(panel.created.val, 1)
  assert_eq(panel.destroyed.val, 1)
}
