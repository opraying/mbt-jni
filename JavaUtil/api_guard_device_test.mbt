///|
/// port-status: smoke
test "a binding newer than the device raises JniError instead of aborting" {
  if !@JniHarness.on_device() {
    return
  }
  let list : @JavaUtil.ArrayList[@JavaLang.JString] = @JavaUtil.ArrayList::new()
  let level = @JniRuntime.device_api()
  assert_true(level >= 33, msg="device API \{level} is below minSdk 33")
  // `ArrayList.addLast` is API 35: generated with `require_api(35)`.
  let outcome = try list.add_last(@JavaLang.JString::new_string("x")) catch {
    e => e.to_string()
  } noraise {
    _ => "ok"
  }
  // The companion answers from the same API level as the guard, so
  // `if X::m_available() { x.m() }` never takes the raise path.
  assert_eq(@JavaUtil.ArrayList::add_last_available(), level >= 35)
  assert_eq(@JniRuntime.api_available(level), true)
  assert_eq(@JniRuntime.api_available(level + 1), false)
  if level >= 35 {
    assert_eq(outcome, "ok")
    assert_eq(list.size(), 1)
  } else {
    assert_eq(
      outcome,
      "java.lang.UnsupportedOperationException: requires API 35, device is \{level}",
    )
    assert_eq(list.size(), 0)
  }
}

///|
/// Cost of the guard: `require_api` alone, and (API 35+) a guarded binding,
/// `ArrayList.addLast` (API 35), next to the unguarded `ArrayList.add` on the
/// same list. Logged, not asserted.
/// port-status: smoke
test "api guard cost" {
  if !@JniHarness.on_device() {
    return
  }
  let n = 200000
  let t0 = @JniHarness.now_ns()
  for _ in 0..<n {
    @JniRuntime.require_api(33)
  }
  let t1 = @JniHarness.now_ns()
  println(
    "bench api_guard require_api_ns_x1000=\{(t1 - t0) * 1000L / n.to_int64()}",
  )
  if @JniRuntime.device_api() < 35 {
    return
  }
  let list : @JavaUtil.ArrayList[@JavaLang.JString] = @JavaUtil.ArrayList::new()
  let item = @JavaLang.JString::new_string("x")
  let m = 20000
  for _ in 0..<2000 {
    list.add_last(item)
    ignore(list.add(item))
  }
  list.clear()
  let mut guarded = 0L
  let mut plain = 0L
  for _ in 0..<5 {
    let a = @JniHarness.now_ns()
    for _ in 0..<m {
      list.add_last(item)
    }
    let b = @JniHarness.now_ns()
    list.clear()
    for _ in 0..<m {
      ignore(list.add(item))
    }
    let c = @JniHarness.now_ns()
    list.clear()
    guarded = guarded + (b - a)
    plain = plain + (c - b)
  }
  let calls = (5 * m).to_int64()
  println(
    "bench api_guard add_last_ns=\{guarded / calls} add_ns=\{plain / calls}",
  )
}
