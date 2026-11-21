///|
fn view_context() -> @AndroidContent.Context? {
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
/// Run `body` on the main looper and wait for it.
fn view_on_main(body : () -> Unit raise) -> Unit raise {
  let done : Ref[Bool] = { val: false }
  let failed : Ref[String] = { val: "" }
  @JniRuntime.run_on_main(fn() {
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
  count : Ref[Int]
  with_view : Ref[Bool]
}

///|
impl @AndroidView.View_OnClickListenerImpl for Clicks with on_click(self, _host, view) {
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
  let clicks = Clicks::{ count: { val: 0 }, with_view: { val: false } }
  let handled : Ref[Bool] = { val: false }
  view_on_main(fn() raise {
    let view = @AndroidView.View::new(context)
    view.set_on_click_listener(Some(@AndroidView.View_OnClickListener::from_impl(clicks)))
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
  let clicks = Clicks::{ count: { val: 0 }, with_view: { val: false } }
  let stub = @AndroidView.View_OnClickListener::from_impl(clicks)
  let hits : Ref[Int] = { val: 0 }
  let proxy = @AndroidView.View_OnClickListener::implement(_ => hits.val = hits.val + 1)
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