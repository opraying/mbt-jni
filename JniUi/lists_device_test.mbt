///|
fn lists_activity() -> @AndroidApp.Activity? {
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
fn two_lists(a : Int32, b : Int32) -> @JniUi.Node {
  @JniUi.column("root", [
    @JniUi.list(
      a,
      fn(i) { "a" + i.to_string() },
      fn(i) { @JniUi.text("A" + i.to_string()) },
      key_name="a",
    ),
    @JniUi.list(
      b,
      fn(i) { "b" + i.to_string() },
      fn(i) { @JniUi.text("B" + i.to_string()) },
      key_name="b",
    ),
  ])
}

///|
test "two lists keep their own adapters" {
  if !@JniHarness.on_device() {
    return
  }
  let failed = @ref.Ref(0)
  let left = @ref.Ref(-1)
  let right = @ref.Ref(-1)
  let left2 = @ref.Ref(-1)
  let right2 = @ref.Ref(-1)
  let done = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    match lists_activity() {
      None => failed.val = 1
      Some(activity) => {
        let mounted = @JniUi.mount(activity, two_lists(3, 5))
        left.val = mounted.list_count_at(0)
        right.val = mounted.list_count_at(1)
        mounted.scroll_list(0, 1)
        mounted.scroll_list(1, 2)
        mounted.rerender(two_lists(4, 5))
        left2.val = mounted.list_count_at(0)
        right2.val = mounted.list_count_at(1)
        mounted.unmount()
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 200 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  println(
    "jni-ui lists " +
    left.val.to_string() +
    " " +
    right.val.to_string() +
    " " +
    left2.val.to_string() +
    " " +
    right2.val.to_string(),
  )
  assert_eq(failed.val, 0)
  assert_eq(left.val, 3)
  assert_eq(right.val, 5)
  assert_eq(left2.val, 4)
  assert_eq(right2.val, 5)
}

///|
fn settle() -> Unit {
  let mut spins = 0
  while spins < 5 {
    @JniHarness.java_gc()
    @JniHarness.sleep_ms(40)
    spins = spins + 1
  }
}

///|
test "unmount releases adapter closures" {
  if !@JniHarness.on_device() {
    return
  }
  settle()
  let base_globals = @JniRuntime.live_globals()
  let base_handles = @JniRuntime.host_handles()
  let base_handlers = @JniRuntime.handler_count()
  let series = @ref.Ref("")
  let first = @ref.Ref(-1)
  let done = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    match lists_activity() {
      None => ()
      Some(activity) => {
        let mut n = 0
        let mut line = ""
        while n < 10 {
          let mounted = @JniUi.mount(activity, two_lists(2, 2))
          mounted.unmount()
          @JniHarness.java_gc()
          let now = @JniRuntime.live_globals()
          if n == 0 {
            first.val = now
          }
          line = line + " " + now.to_string()
          n = n + 1
        }
        series.val = line
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 200 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  settle()
  let end = @JniRuntime.live_globals()
  println(
    "jni-ui globals " +
    base_globals.to_string() +
    series.val +
    " end " +
    end.to_string() +
    " handles " +
    base_handles.to_string() +
    " -> " +
    @JniRuntime.host_handles().to_string() +
    " handlers " +
    base_handlers.to_string() +
    " -> " +
    @JniRuntime.handler_count().to_string(),
  )
  assert_true(@JniRuntime.host_handles() <= base_handles)
  assert_true(end <= base_globals + 2)
  assert_true(end <= first.val)
  assert_true(@JniRuntime.handler_count() <= base_handlers + 2)
}
