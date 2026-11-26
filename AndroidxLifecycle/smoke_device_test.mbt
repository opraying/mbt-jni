///|
fn harness_context() -> @AndroidContent.Context? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidContent.Context::from_jobject(obj))
  }
}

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
/// A MoonBit `ViewModel` (generated stub `mbt.sub.androidx.lifecycle.ViewModel`);
/// `ViewModelProvider.NewInstanceFactory` creates it by reflection.
priv struct Counted {
  cleared : Ref[Int32]
}

///|
impl @AndroidxLifecycle.ViewModelImpl for Counted with fn on_cleared(
  self,
  _host,
) {
  self.cleared.val = self.cleared.val + 1
}

///|
/// port-status: smoke
test "ViewModelProvider caches per store and clears" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match harness_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let cleared : Ref[Int32] = { val: 0, }
  @AndroidxLifecycle.ViewModel::register_impl_factory(_ => {
    (Counted::{ cleared, } : &@AndroidxLifecycle.ViewModelImpl)
  })
  let class_ = match
    context
    .class_loader()
    .load_class(@AndroidxLifecycle.ViewModel::impl_class_name()) {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let store = @AndroidxLifecycle.ViewModelStore::new()
  let provider = @AndroidxLifecycle.ViewModelProvider::new_view_model_store_factory(
    store,
    @AndroidxLifecycle.ViewModelProvider_NewInstanceFactory::new(),
  )
  let first = provider.get(class_)
  let second = provider.get(class_)
  assert_true(first == second)
  assert_eq(store.keys().size(), 1)
  assert_eq(cleared.val, 0)
  store.clear()
  assert_eq(cleared.val, 1)
}

///|
/// port-status: smoke
test "LiveData and the host lifecycle on the main thread" {
  if !@JniHarness.on_device() {
    return
  }
  let owner = match ax_host() {
    None => {
      assert_true(false)
      return
    }
    Some(a) => a.as_lifecycle_owner()
  }
  let value : Ref[String] = { val: "", }
  let resumed : Ref[Bool] = { val: false, }
  let ok = on_main(fn() {
    let data : @AndroidxLifecycle.MutableLiveData[@JavaLang.JString] = @AndroidxLifecycle.MutableLiveData::new()
    data.set_value(@JavaLang.JString::new_string("live"))
    value.val = match data.value() {
      Some(s) => s.to_string_()
      None => ""
    }
    let state = owner.lifecycle().current_state()
    resumed.val = state.is_at_least(
      @AndroidxLifecycle.Lifecycle_State::get_resumed(),
    )
  })
  assert_true(ok)
  assert_eq(value.val, "live")
  assert_true(resumed.val)
}
