///|
fn harness_context() -> @AndroidContent.Context? {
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
fn static_int(class_name : Bytes, name : Bytes) -> Int {
  @JniRuntime.lookup_member(class_name, name, b"()I", true).invoke_static_i32(
    @JniRuntime.Args::make(0),
  )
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
  let class_ = match context.get_class_loader().load_class("research.mbt.testharness.ProbeViewModel") {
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
  let before = static_int(b"research/mbt/testharness/ProbeViewModel", b"clearedCount")
  store.clear()
  assert_eq(static_int(b"research/mbt/testharness/ProbeViewModel", b"clearedCount"), before + 1)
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
    Some(obj) => @AndroidxLifecycle.LifecycleOwner::from_jobject(obj)
  }
  let value : Ref[String] = { val: "" }
  let resumed : Ref[Bool] = { val: false }
  let ok = on_main(fn() {
    let data : @AndroidxLifecycle.MutableLiveData[@JavaLang.JString] = @AndroidxLifecycle.MutableLiveData::new()
    data.set_value(@JavaLang.JString::new_string("live"))
    value.val = match data.get_value() {
      Some(s) => s.to_string_()
      None => ""
    }
    let state = owner.get_lifecycle().get_current_state()
    resumed.val = state.is_at_least(@AndroidxLifecycle.Lifecycle_State::get_resumed())
  })
  assert_true(ok)
  assert_eq(value.val, "live")
  assert_true(resumed.val)
}