///|
fn stress_tree(round : Int32, step : Int32) -> @JniUi.Node {
  let a = @JniUi.text(
    "r" + round.to_string() + "-s" + step.to_string(),
    key="a",
  )
  let b = @JniUi.button("btn-" + step.to_string(), fn() { () }, key="b")
  let c = @JniUi.edit("draft-" + step.to_string(), fn(_s) { () }, key="c")
  let items = if step % 2 == 0 { [a, b, c] } else { [c, a, b] }
  let rows = @JniUi.list(
    100,
    fn(i) { "k-" + i.to_string() },
    fn(i) { @JniUi.text("row-" + i.to_string()) },
    key_name="list",
  )
  @JniUi.column("root", [items[0], items[1], items[2], rows])
}

///|
test "stress rapid mount rerender unmount cycles" {
  if !@JniHarness.on_device() {
    return
  }
  let probe = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
    true,
  )
  let done = @ref.Ref(0)
  let failed = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    match probe.invoke_static_obj(@JniRuntime.Args::make(0)) {
      None => failed.val = 1
      Some(act_obj) => {
        let activity = @AndroidApp.Activity::from_jobject(act_obj)
        // Warm up one cycle so static MemberCells and insets_proxy are resident.
        let warm = @JniUi.mount(activity, stress_tree(0, 0))
        warm.rerender(stress_tree(0, 1))
        warm.unmount()
        let base_globals = @JniRuntime.live_globals()
        let base_handles = @JniRuntime.host_handles()
        let mut r = 0
        while r < 5 {
          let t0 = @JniRuntime.mono_ns()
          let mut c = 0
          while c < 10 {
            let m = @JniUi.mount(activity, stress_tree(r, c))
            let mut s = 0
            while s < 10 {
              m.rerender(stress_tree(r, c * 10 + s))
              s = s + 1
            }
            m.unmount()
            c = c + 1
          }
          let dt = @JniRuntime.mono_ns() - t0
          let g = @JniRuntime.live_globals()
          let h = @JniRuntime.handler_count()
          let hh = @JniRuntime.host_handles()
          let rss = @JniHarness.rss_kb()
          println(
            "stress-ui round=" +
            (r + 1).to_string() +
            " mounts=10 rerenders=100 ns=" +
            dt.to_string() +
            " live_globals=" +
            g.to_string() +
            " handler_count=" +
            h.to_string() +
            " host_handles=" +
            hh.to_string() +
            " rss_kb=" +
            rss.to_string(),
          )
          if hh > base_handles + 1 {
            failed.val = 2
          }
          if g > base_globals + 16 {
            failed.val = 3
          }
          r = r + 1
        }
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 500 {
    @JniHarness.sleep_ms(50)
    spins = spins + 1
  }
  assert_eq(done.val, 1)
  assert_eq(failed.val, 0)
  // Trigger ART GC + Cleaner on the test thread to prove all 100 button/edit
  // MbtHandler proxies created across 50 mounts are reclaimed (no cycles).
  let mut gc_spins = 0
  while @JniRuntime.handler_count() > 2 && gc_spins < 20 {
    @JniHarness.java_gc()
    @JniHarness.sleep_ms(30)
    gc_spins = gc_spins + 1
  }
  println(
    "stress-ui post-gc live_globals=" +
    @JniRuntime.live_globals().to_string() +
    " handler_count=" +
    @JniRuntime.handler_count().to_string() +
    " host_handles=" +
    @JniRuntime.host_handles().to_string() +
    " rss_kb=" +
    @JniHarness.rss_kb().to_string(),
  )
  assert_true(@JniRuntime.handler_count() <= 2)
}
