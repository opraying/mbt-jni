///|
fn view_context() -> @AndroidContent.Context? {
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
/// Run `body` on the main looper and wait for it.
fn view_on_main(body : () -> Unit raise) -> Unit raise {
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
  assert_true(done.val)
  assert_eq(failed.val, "")
}

///|
/// A MoonBit `View.OnClickListener` (generated stub).
priv struct Clicks {
  count : Ref[Int32]
  with_view : Ref[Bool]
}

///|
impl @AndroidView.View_OnClickListenerImpl for Clicks with fn on_click(
  self,
  _host,
  view,
) {
  self.count.val = self.count.val + 1
  self.with_view.val = view is Some(_)
}

///|
/// port-status: subclass
test "View.performClick calls a MoonBit OnClickListener" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match view_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let clicks = Clicks::{ count: { val: 0, }, with_view: { val: false, }, }
  let handled : Ref[Bool] = { val: false, }
  view_on_main(fn() raise {
    let view = @AndroidView.View::new(context)
    view.set_on_click_listener(
      Some(@AndroidView.View_OnClickListener::from_impl(clicks)),
    )
    handled.val = view.perform_click()
    ignore(view.perform_click())
  })
  assert_true(handled.val)
  assert_eq(clicks.count.val, 2)
  assert_true(clicks.with_view.val)
}

///|
/// Java -> MoonBit call cost: generated stub vs `java.lang.reflect.Proxy`
/// (`View_OnClickListener::implement`). Logged, not asserted.
/// port-status: subclass
test "stub and proxy listener call cost" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match view_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let view = @AndroidView.View::new(context)
  let clicks = Clicks::{ count: { val: 0, }, with_view: { val: false, }, }
  let stub = @AndroidView.View_OnClickListener::from_impl(clicks)
  let hits : Ref[Int32] = { val: 0, }
  let proxy = @AndroidView.View_OnClickListener::implement(_ => {
    hits.val = hits.val + 1
  })
  let n = 20000
  for _ in 0..<1000 {
    stub.on_click(view)
    proxy.on_click(view)
  }
  let t0 = @JniHarness.now_ns()
  for _ in 0..<n {
    stub.on_click(view)
  }
  let t1 = @JniHarness.now_ns()
  for _ in 0..<n {
    proxy.on_click(view)
  }
  let t2 = @JniHarness.now_ns()
  let stub_ns = (t1 - t0) / n.to_int64()
  let proxy_ns = (t2 - t1) / n.to_int64()
  println("bench listener stub_ns=\{stub_ns} proxy_ns=\{proxy_ns}")
  assert_eq(clicks.count.val, n + 1000)
  assert_eq(hits.val, n + 1000)
}

///|
priv struct CustomView {
  measured : Ref[Bool]
  super_measured_w : Ref[Int32]
  touched : Ref[Bool]
  super_touched : Ref[Bool]
}

///|
impl @AndroidView.ViewImpl for CustomView with fn on_measure(
  self,
  host,
  width_spec,
  height_spec,
) {
  self.measured.val = true
  host.super_on_measure(width_spec, height_spec)
  self.super_measured_w.val = host.measured_width()
  host.set_measured_dimension(123, 77)
}

///|
impl @AndroidView.ViewImpl for CustomView with fn on_touch_event(
  self,
  host,
  event,
) {
  self.touched.val = true
  self.super_touched.val = host.super_on_touch_event(event)
  true
}

///|
test "B2 subclass View manual super, non-void super, and second ctor" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match view_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let cv = CustomView::{
    measured: { val: false, },
    super_measured_w: { val: -1, },
    touched: { val: false, },
    super_touched: { val: true, },
  }
  let got_w : Ref[Int32] = { val: 0, }
  let got_h : Ref[Int32] = { val: 0, }
  let dispatched_touch : Ref[Bool] = { val: false, }
  view_on_main(fn() raise {
    // Use the second constructor (Context, AttributeSet?) via from_impl_context_attribute_set.
    let custom = @AndroidView.View::from_impl_context_attribute_set(
      cv,
      context,
      None,
    )
    let w_spec = @AndroidView.View_MeasureSpec::make_measure_spec(
      50,
      @AndroidView.View_MeasureSpec_EXACTLY,
    )
    let h_spec = @AndroidView.View_MeasureSpec::make_measure_spec(
      40,
      @AndroidView.View_MeasureSpec_EXACTLY,
    )
    custom.measure(w_spec, h_spec)
    got_w.val = custom.measured_width()
    got_h.val = custom.measured_height()
    let ev = @AndroidView.MotionEvent::obtain_long_long_int_float_float_int(
      0L, 0L, 0, 10.0F, 20.0F, 0,
    ).unwrap()
    dispatched_touch.val = custom.dispatch_touch_event(ev)
    ev.recycle()
  })
  assert_true(cv.measured.val)
  assert_eq(cv.super_measured_w.val, 50)
  assert_eq(got_w.val, 123)
  assert_eq(got_h.val, 77)
  assert_true(cv.touched.val)
  assert_true(!cv.super_touched.val)
  assert_true(dispatched_touch.val)
}

///|
test "B1 generalized SAM View_OnTouchListener multi-arg non-void return" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match view_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let seen_view : Ref[Bool] = { val: false, }
  let seen_action : Ref[Int32] = { val: -1, }
  let dispatched : Ref[Bool] = { val: false, }
  view_on_main(fn() raise {
    let view = @AndroidView.View::new(context)
    let listener = @AndroidView.View_OnTouchListener::implement(fn(v, ev) {
      seen_view.val = v is Some(_)
      match ev {
        Some(m) => seen_action.val = m.action()
        None => ()
      }
      true
    })
    view.set_on_touch_listener(listener)
    let ev = @AndroidView.MotionEvent::obtain_long_long_int_float_float_int(
      0L, 0L, 0, 5.0F, 6.0F, 0,
    ).unwrap()
    dispatched.val = view.dispatch_touch_event(ev)
    ev.recycle()
  })
  assert_true(seen_view.val)
  assert_eq(seen_action.val, 0)
  assert_true(dispatched.val)
}
