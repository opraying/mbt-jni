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
test "ConstraintSet sizes and pins a child" {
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
  let width : Ref[Int] = { val: -1 }
  let found : Ref[Bool] = { val: false }
  let ok = on_main(fn() {
    let layout = @AndroidxConstraintlayoutWidget.ConstraintLayout::new(context)
    let child = @AndroidView.View::new(context)
    let id = @AndroidView.View::generate_view_id()
    child.set_id(id)
    layout.add_view(child)
    let set = @AndroidxConstraintlayoutWidget.ConstraintSet::new()
    set.clone(layout)
    set.connect(
      id,
      @AndroidxConstraintlayoutWidget.ConstraintSet_TOP,
      @AndroidxConstraintlayoutWidget.ConstraintSet_PARENT_ID,
      @AndroidxConstraintlayoutWidget.ConstraintSet_TOP,
    )
    set.constrain_width(id, 120)
    set.constrain_height(id, 40)
    set.apply_to(layout)
    let spec = @AndroidView.View_MeasureSpec::make_measure_spec(
      600,
      @AndroidView.View_MeasureSpec_EXACTLY,
    )
    layout.measure(spec, spec)
    width.val = child.get_measured_width()
    found.val = layout.get_view_by_id(id) is Some(_)
  })
  assert_true(ok)
  assert_true(found.val)
  assert_eq(width.val, 120)
}