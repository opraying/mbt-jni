///|
fn discard(obj : @JniRuntime.JObject) -> Unit {
  ignore(obj)
}

///|
fn weak_of(obj : @JniRuntime.JObject) -> @JniRuntime.JWeak raise {
  let weak = @JniRuntime.JWeak::new(obj)
  assert_true(weak.upgrade() is Some(_))
  weak
}

///|
fn probe_string(
  name : Bytes,
  sig : Bytes,
  runnable : @JniRuntime.JObject,
) -> String {
  let cell = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe", name, sig, true,
  )
  let args = cell.borrow_args(1)
  args.set_obj(0, runnable)
  let text = match cell.invoke_static_obj(args) {
    Some(obj) => obj.as_string()
    None => ""
  }
  @JniRuntime.keepalive(runnable)
  cell.release_args()
  text
}

///|
fn probe_int(
  name : Bytes,
  sig : Bytes,
  runnable : @JniRuntime.JObject,
) -> Int32 {
  let cell = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe", name, sig, true,
  )
  let args = cell.borrow_args(1)
  args.set_obj(0, runnable)
  let value = cell.invoke_static_i32(args)
  @JniRuntime.keepalive(runnable)
  cell.release_args()
  value
}

///|
test "java calls moonbit runnable" {
  if !@JniHarness.on_device() {
    return
  }
  let hits = @ref.Ref(0)
  let task = @JniRuntime.runnable(fn() { hits.val = hits.val + 1 })
  let text = probe_string(
    b"callRunnable", b"(Ljava/lang/Runnable;)Ljava/lang/String;", task,
  )
  assert_eq(text, "")
  assert_eq(hits.val, 1)
}

///|
test "java thread runs moonbit code" {
  if !@JniHarness.on_device() {
    return
  }
  let hits = @ref.Ref(0)
  let task = @JniRuntime.runnable(fn() { hits.val = 7 })
  let code = probe_int(b"callOnThread", b"(Ljava/lang/Runnable;)I", task)
  assert_eq(code, 1)
  assert_eq(hits.val, 7)
}

///|
test "callback reenters the same member cell" {
  if !@JniHarness.on_device() {
    return
  }
  let cell = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe", b"callRunnable", b"(Ljava/lang/Runnable;)Ljava/lang/String;",
    true,
  )
  let inner_ran = @ref.Ref(false)
  let inner = @JniRuntime.runnable(fn() { inner_ran.val = true })
  let outer = @JniRuntime.runnable(fn() {
    let nested = cell.borrow_args(1)
    nested.set_obj(0, inner)
    let _again = cell.invoke_static_obj(nested)
    @JniRuntime.keepalive(inner)
    cell.release_args()
  })
  let args = cell.borrow_args(1)
  args.set_obj(0, outer)
  let marker = args.slots()[0]
  let _text = cell.invoke_static_obj(args)
  @JniRuntime.keepalive(outer)
  assert_eq(args.slots()[0], marker)
  cell.release_args()
  assert_true(inner_ran.val)
}

///|
test "callback raise becomes runtime exception" {
  if !@JniHarness.on_device() {
    return
  }
  let task = @JniRuntime.implement([b"java/lang/Runnable"], (_name, _args) => {
    raise @JniRuntime.Missing
    None
  })
  let text = probe_string(
    b"callRunnable", b"(Ljava/lang/Runnable;)Ljava/lang/String;", task,
  )
  assert_eq(text, "java.lang.RuntimeException")
}

///|
test "pthread posts onto the main looper" {
  if !@JniHarness.on_device() {
    return
  }
  let ran = @ref.Ref(0)
  let on_main = @ref.Ref(0)
  @JniHarness.arm_on_main(fn() {
    ran.val = 1
    if @JniHarness.is_main_looper() {
      on_main.val = 1
    }
  })
  let cell = @JniRuntime.MemberCell::make(
    b"research/mbt/testharness/Probe", b"postFromThread", b"()I", true,
  )
  assert_eq(cell.invoke_static_i32(@JniRuntime.Args::make(0)), 1)
  let mut spins = 0
  while ran.val == 0 && spins < 50 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(ran.val, 1)
  assert_eq(on_main.val, 1)
}

///|
/// Regression: tests used to start from onCreate, before the first frame, so a
/// main-looper callback raced window setup and the first draw (up to ~1 s on the
/// emulator) and "main callback runs during callbox wait" failed about 1 in 3.
test "harness starts tests after the first frame" {
  if !@JniHarness.on_device() {
    return
  }
  let drawn = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"firstFrameDrawn", b"()Z", true,
  )
  assert_true(drawn.invoke_static_bool(@JniRuntime.Args::make(0)))
}

///|
test "main callback runs during callbox wait" {
  if !@JniHarness.on_device() {
    return
  }
  let box = @JniRuntime.CallBox::new()
  let task = @JniRuntime.runnable(fn() { @JniHarness.ui_flag_set() })
  @JniRuntime.run_async(() => {
    @JniHarness.mark_waiting()
    box.wait()
  })
  let ok = @JniHarness.probe_ui_while_waiting(box, task)
  assert_eq(ok, 1)
}

///|
test "callbox wait leaves the main looper running" {
  if !@JniHarness.on_device() {
    return
  }
  let box = @JniRuntime.CallBox::new()
  let ticks = @JniHarness.drive_wait(box)
  assert_true(@JniHarness.wait_finished())
  assert_true(ticks > 0)
}

///|
test "discarded runnables release handlers and globals" {
  if !@JniHarness.on_device() {
    return
  }
  discard(@JniRuntime.runnable(fn() {  }))
  @JniHarness.java_gc()
  @JniHarness.sleep_ms(200)
  let base_handlers = @JniRuntime.handler_count()
  let base_globals = @JniRuntime.live_globals()
  let mut i = 0
  while i < 10000 {
    discard(@JniRuntime.runnable(fn() {  }))
    i = i + 1
  }
  let mut spins = 0
  while spins < 30 {
    @JniHarness.java_gc()
    if @JniRuntime.handler_count() <= base_handlers + 2 &&
      @JniRuntime.live_globals() <= base_globals + 2 {
      break
    }
    @JniHarness.sleep_ms(100)
    spins = spins + 1
  }
  // At most the baseline: the runnable discarded before the baseline may be
  // collected during the loop, so equality would flake. A leak of the 10000
  // proxies stays far above it.
  let handlers = @JniRuntime.handler_count()
  let globals = @JniRuntime.live_globals()
  assert_true(
    handlers <= base_handlers && globals <= base_globals,
    msg="handlers \{handlers} (base \{base_handlers}), globals \{globals} (base \{base_globals})",
  )
}

///|
test "weak upgrade fails after the object is collected" {
  if !@JniHarness.on_device() {
    return
  }
  let weak = match @JniRuntime.jstring("x") {
    Some(obj) => weak_of(obj)
    None => return
  }
  let mut spins = 0
  while spins < 20 {
    @JniHarness.java_gc()
    @JniHarness.sleep_ms(50)
    if @JniRuntime.weak_cleared(weak) {
      break
    }
    spins = spins + 1
  }
  assert_true(@JniRuntime.weak_cleared(weak))
}

///|
test "implement_sig dispatches by descriptor and handles Object methods" {
  if !@JniHarness.on_device() {
    return
  }
  let seen = @ref.Ref("")
  let cmp = @JniRuntime.implement_sig([b"java/util/Comparator"], fn(sig, args) {
    seen.val = sig
    if sig == "compare(Ljava/lang/Object;Ljava/lang/Object;)I" &&
      args.length() >= 2 {
      let a = match args[0] {
        Some(o) => o.to_string()
        None => ""
      }
      let b = match args[1] {
        Some(o) => o.to_string()
        None => ""
      }
      let r = if a < b { -1 } else if a > b { 1 } else { 0 }
      return Some(@JniRuntime.box_int(r))
    }
    None
  })
  let eq_cell = @JniRuntime.MemberCell::make(
    b"java/util/Comparator", b"equals", b"(Ljava/lang/Object;)Z", false,
  )
  let eargs = eq_cell.borrow_args(1)
  eargs.set_obj(0, cmp)
  assert_true(eq_cell.invoke_bool(cmp, eargs))
  eq_cell.release_args()
  assert_eq(seen.val, "")
  let cmp_cell = @JniRuntime.MemberCell::make(
    b"java/util/Comparator", b"compare", b"(Ljava/lang/Object;Ljava/lang/Object;)I",
    false,
  )
  let s1 = @JniRuntime.jstring("apple").unwrap()
  let s2 = @JniRuntime.jstring("banana").unwrap()
  let cargs = cmp_cell.borrow_args(2)
  cargs.set_obj(0, s1)
  cargs.set_obj(1, s2)
  let res = cmp_cell.invoke_i32(cmp, cargs)
  @JniRuntime.keepalive(s1)
  @JniRuntime.keepalive(s2)
  cmp_cell.release_args()
  assert_eq(res, -1)
  assert_eq(seen.val, "compare(Ljava/lang/Object;Ljava/lang/Object;)I")
}

///|
test "callback raising JniError::Exception rethrows exact Java Throwable" {
  if !@JniHarness.on_device() {
    return
  }
  let task = @JniRuntime.implement([b"java/lang/Runnable"], (_name, _args) => {
    let ctor = @JniRuntime.lookup_member(
      b"java/lang/IllegalStateException", b"<init>", b"(Ljava/lang/String;)V", false,
    )
    let msg = @JniRuntime.jstring("exact-throwable-你好").unwrap()
    let a = @JniRuntime.Args::make(1)
    a.set_obj(0, msg)
    let ex = ctor.invoke_new(a).unwrap()
    @JniRuntime.keepalive(msg)
    raise @JniRuntime.JniError::Exception(ex)
    None
  })
  let text = probe_string(
    b"callRunnable", b"(Ljava/lang/Runnable;)Ljava/lang/String;", task,
  )
  assert_eq(text, "java.lang.IllegalStateException")
}
