///|
/// `future_await` / `await_suspend` on the process async thread. A file of
/// its own: `start_async` runs once per process.

///|
fn describe(r : Result[@JniRuntime.JObject?, Error]) -> String {
  outcome(() => r.unwrap_or_error())
}

///|
/// port-status: smoke
test "async: future_await and await_suspend suspend the task" {
  if !@JniHarness.on_device() {
    return
  }
  let future = settable()
  let later = deferred(None, false)
  let log : Array[String] = []
  let finished : Ref[Bool] = { val: false, }
  @JniRuntime.run_async(() => {
    log.push(
      describe(Ok(@JniRuntime.future_await(future)) catch { e => Err(e) }),
    )
    log.push(
      describe(
        Ok(@JniRuntime.await_suspend(c => await_deferred(later, c))) catch {
          e => Err(e)
        },
      ),
    )
    let ready = deferred(Some(jstr("now")), true) catch { _ => later }
    log.push(
      describe(
        Ok(@JniRuntime.await_suspend(c => await_deferred(ready, c))) catch {
          e => Err(e)
        },
      ),
    )
    finished.val = true
  })
  @JniHarness.sleep_ms(50)
  // Both are still pending: the async task is parked, not this thread.
  assert_eq(log, [])
  assert_true(settable_set(future, jstr("from future")))
  let mut spins = 0
  while log.length() < 1 && spins < 200 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_eq(log, ["ok:from future"])
  complete_deferred(later, jstr("from deferred"))
  spins = 0
  while !finished.val && spins < 200 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_true(finished.val)
  assert_eq(log, ["ok:from future", "ok:from deferred", "ok:now"])
}
