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
test "RecyclerView takes a LinearLayoutManager" {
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
  let orientation : Ref[Int] = { val: -1 }
  let attached : Ref[Bool] = { val: false }
  let fixed : Ref[Bool] = { val: false }
  let ok = on_main(fn() {
    let list = @AndroidxRecyclerviewWidget.RecyclerView::new(context)
    let layout = @AndroidxRecyclerviewWidget.LinearLayoutManager::new(context)
    list.set_layout_manager(Some(layout))
    attached.val = list.get_layout_manager() is Some(_)
    orientation.val = layout.get_orientation()
    list.set_has_fixed_size(true)
    fixed.val = list.has_fixed_size()
  })
  assert_true(ok)
  assert_true(attached.val)
  assert_eq(orientation.val, @AndroidxRecyclerviewWidget.RecyclerView_VERTICAL)
  assert_true(fixed.val)
}