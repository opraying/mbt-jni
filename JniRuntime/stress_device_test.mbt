///|
fn drop_obj(_obj : @JniRuntime.JObject) -> Unit {
  ()
}

///|
test "stress ref churn 1M cycles with RSS and global ref curve" {
  if !@JniHarness.on_device() {
    return
  }
  let value_of = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"valueOf",
    b"(I)Ljava/lang/String;",
    true,
  )
  let obj_cls = match @JniRuntime.find_class(b"java/lang/Object") {
    Some(c) => c
    None => {
      assert_true(false)
      return
    }
  }
  let warm_args = value_of.borrow_args(1)
  warm_args.set_i32(0, 1)
  ignore(value_of.invoke_static_obj(warm_args))
  value_of.release_args()
  @JniHarness.java_gc()
  let base_globals = @JniRuntime.live_globals()
  let base_handlers = @JniRuntime.handler_count()
  let base_handles = @JniRuntime.host_handles()
  let mut first_rss = 0L
  let mut last_rss = 0L
  let int_buf = FixedArray::make(64, 0)
  let mut r = 0
  while r < 5 {
    let t0 = @JniRuntime.mono_ns()
    // 1. 150,000 local-frame cycles (batched 15 per frame -> 10,000 frames)
    let mut f = 0
    while f < 10000 {
      @JniRuntime.with_local_frame(20, fn() {
        let mut k = 0
        while k < 15 {
          let args = value_of.borrow_args(1)
          args.set_i32(0, f * 15 + k)
          ignore(value_of.invoke_static_local(args))
          value_of.release_args()
          k = k + 1
        }
      })
      f = f + 1
    }
    // 2. 25,000 jstring + UTF-16 round trips (JObject global ref churn)
    let mut s = 0
    while s < 25000 {
      match @JniRuntime.jstring("stress-utf16-\u{1F680}") {
        Some(jstr) => {
          let back = jstr.as_string()
          if back.length() == 0 {
            assert_true(false)
          }
        }
        None => assert_true(false)
      }
      s = s + 1
    }
    // 3. 15,000 JWeak create + upgrade cycles
    let mut w = 0
    while w < 15000 {
      match @JniRuntime.jstring("weak-ref") {
        Some(strong) => {
          let weak = @JniRuntime.JWeak::new(strong)
          match weak.upgrade() {
            Some(up) => drop_obj(up)
            None => assert_true(false)
          }
          @JniRuntime.keepalive(strong)
        }
        None => assert_true(false)
      }
      w = w + 1
    }
    // 4. 10,000 primitive + object array cycles
    let mut a = 0
    while a < 5000 {
      match @JniRuntime.new_int_array(64) {
        Some(arr) => {
          int_buf[0] = a
          @JniRuntime.int_array_set(arr, 0, int_buf)
          @JniRuntime.int_array_get(arr, 0, int_buf)
          assert_eq(int_buf[0], a)
        }
        None => assert_true(false)
      }
      match @JniRuntime.new_object_array(obj_cls, 4, None) {
        Some(oarr) => {
          @JniRuntime.object_array_set(oarr, 0, Some(obj_cls))
          match @JniRuntime.object_array_get(oarr, 0) {
            Some(got) => drop_obj(got)
            None => assert_true(false)
          }
        }
        None => assert_true(false)
      }
      a = a + 1
    }
    let dt = @JniRuntime.mono_ns() - t0
    let ops_sec = if dt > 0L { 200000L * 1000000000L / dt } else { 0L }
    let g = @JniRuntime.live_globals()
    let h = @JniRuntime.handler_count()
    let hh = @JniRuntime.host_handles()
    let rss = @JniHarness.rss_kb()
    if r == 0 {
      first_rss = rss
    }
    last_rss = rss
    println(
      "stress-ref round=" +
      (r + 1).to_string() +
      " ops=200000 ns=" +
      dt.to_string() +
      " ops_per_sec=" +
      ops_sec.to_string() +
      " live_globals=" +
      g.to_string() +
      " handler_count=" +
      h.to_string() +
      " host_handles=" +
      hh.to_string() +
      " rss_kb=" +
      rss.to_string(),
    )
    assert_true(g <= base_globals + 4)
    assert_eq(h, base_handlers)
    assert_eq(hh, base_handles)
    r = r + 1
  }
  drop_obj(obj_cls)
  // RSS should remain bounded (< 32 MB growth across 1M cycles)
  assert_true(last_rss - first_rss < 32768L)
}

///|
test "stress multithreaded MbtHandler callbacks and Scoped GIL transitions" {
  if !@JniHarness.on_device() {
    return
  }
  let runner = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe",
    b"runConcurrentWithMain",
    b"(Ljava/lang/Runnable;Ljava/lang/Runnable;III)I",
    true,
  )
  @JniHarness.java_gc()
  let base_handlers = @JniRuntime.handler_count()
  let base_globals = @JniRuntime.live_globals()
  let mut r = 0
  while r < 4 {
    let t0 = @JniRuntime.mono_ns()
    let bg_hits = @ref.Ref(0)
    let main_hits = @ref.Ref(0)
    let bg_task = @JniRuntime.runnable(fn() {
      bg_hits.val = bg_hits.val + 1
      match @JniRuntime.jstring("bg") {
        Some(s) => ignore(s.as_string())
        None => ()
      }
    })
    let main_task = @JniRuntime.runnable(fn() {
      main_hits.val = main_hits.val + 1
      match @JniRuntime.jstring("ui") {
        Some(s) => ignore(s.as_string())
        None => ()
      }
    })
    let args = runner.borrow_args(5)
    args.set_obj(0, bg_task)
    args.set_obj(1, main_task)
    args.set_i32(2, 4) // 4 Java executor threads
    args.set_i32(3, 2500) // 2,500 calls/thread = 10,000 bg calls
    args.set_i32(4, 100) // 100 concurrent main-looper posts
    let done = runner.invoke_static_i32(args)
    runner.release_args()
    @JniRuntime.keepalive(bg_task)
    @JniRuntime.keepalive(main_task)
    let dt = @JniRuntime.mono_ns() - t0
    assert_eq(done, 10100)
    assert_eq(bg_hits.val, 10000)
    assert_eq(main_hits.val, 100)
    // Drop proxies and verify Cleaner releases handlers (Scoped GIL N -> 0)
    let mut spins = 0
    while @JniRuntime.handler_count() > base_handlers && spins < 20 {
      @JniHarness.java_gc()
      @JniHarness.sleep_ms(30)
      spins = spins + 1
    }
    let ops_sec = if dt > 0L { 10100L * 1000000000L / dt } else { 0L }
    println(
      "stress-mt round=" +
      (r + 1).to_string() +
      " callbacks=10100 ns=" +
      dt.to_string() +
      " ops_per_sec=" +
      ops_sec.to_string() +
      " live_globals=" +
      @JniRuntime.live_globals().to_string() +
      " handler_count=" +
      @JniRuntime.handler_count().to_string() +
      " rss_kb=" +
      @JniHarness.rss_kb().to_string(),
    )
    assert_eq(@JniRuntime.handler_count(), base_handlers)
    assert_true(@JniRuntime.live_globals() <= base_globals + 4)
    r = r + 1
  }
}

///|
test "stress concurrent CallBox async and run_on_main" {
  if !@JniHarness.on_device() {
    return
  }
  let main_ran = @ref.Ref(0)
  let t0 = @JniRuntime.mono_ns()
  let mut i = 0
  while i < 50 {
    @JniRuntime.dispatch_main(fn() { main_ran.val = main_ran.val + 1 })
    i = i + 1
  }
  let mut spins = 0
  while main_ran.val < 50 && spins < 100 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_eq(main_ran.val, 50)
  let box = @JniRuntime.CallBox::new()
  let ticks = @JniHarness.drive_wait(box)
  assert_true(@JniHarness.wait_finished())
  assert_true(ticks > 0)
  let dt = @JniRuntime.mono_ns() - t0
  println(
    "stress-async posts=50 callbox_ticks=" +
    ticks.to_string() +
    " ns=" +
    dt.to_string() +
    " live_globals=" +
    @JniRuntime.live_globals().to_string() +
    " rss_kb=" +
    @JniHarness.rss_kb().to_string(),
  )
}
