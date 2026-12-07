///|
test "JniError.Missing and host markers: Show, Debug, Eq, domain, code, is_*" {
  let err : @JniRuntime.JniError = Missing
  inspect(err, content="JniError.Missing")
  assert_eq(err, @JniRuntime.JniError::Missing)
  debug_inspect(err, content="JniError.Missing")
  assert_true(err.throwable() is None)
  assert_eq(err.message(), "")
  assert_eq(err.class_name(), "")
  assert_eq(err.domain(), "jni")
  assert_eq(err.code(), 0)
  assert_eq(err.stack_trace(), "")
  assert_true(!err.is_instance(b"java/lang/Throwable"))
  assert_true(!err.is_unavailable())
  assert_true(!err.is_timeout())
  assert_true(!err.is_cancelled())
  assert_true(@JniRuntime.DirectBuffer::alloc(-1) is None)

  let to = @JniRuntime.JniError::timeout()
  assert_true(to.is_timeout())
  assert_true(!to.is_cancelled())
  assert_true(!to.is_unavailable())
  assert_eq(to.domain(), "jni")
  assert_eq(to.code(), 0)
  assert_eq(to.message(), "timed out")
  assert_true(to.throwable() is None)
  assert_eq(to, @JniRuntime.JniError::timeout())

  let ca = @JniRuntime.JniError::cancelled()
  assert_true(ca.is_cancelled())
  assert_true(!ca.is_timeout())
  assert_true(!ca.is_unavailable())
  assert_eq(ca.domain(), "jni")
  assert_eq(ca.code(), 0)
  assert_eq(ca.message(), "cancelled")
  assert_true(ca != to)
  assert_true(ca != err)
}

///|
test "WeakRef[T] compiles and reports cleared on host without JVM" {
  let obj = @JniRuntime.null_object()
  let wr : @JniRuntime.WeakRef[@JniRuntime.JObject] = @JniRuntime.WeakRef::new(
    obj,
  )
  assert_true(wr.is_cleared())
  assert_true(wr.get() is None)
  let mut tapped = false
  let ret = obj.tap(_ => tapped = true)
  assert_true(tapped)
  assert_true(physical_equal(ret, obj))
}

///|
test "Subscription cancel is idempotent and tracks active state" {
  let count : Ref[Int32] = { val: 0, }
  let sub = @JniRuntime.Subscription::new(fn() { count.val = count.val + 1 })
  assert_true(sub.is_active())
  sub.cancel()
  assert_true(!sub.is_active())
  assert_eq(count.val, 1)
  sub.cancel()
  assert_true(!sub.is_active())
  assert_eq(count.val, 1)

  let empty = @JniRuntime.Subscription::empty()
  assert_true(!empty.is_active())
  empty.cancel()
  assert_true(!empty.is_active())

  let flag = @ref.Ref(true)
  let with_probe = @JniRuntime.Subscription::with_active(
    fn() { flag.val = false },
    fn() { flag.val },
  )
  assert_true(with_probe.is_active())
  flag.val = false
  assert_true(!with_probe.is_active())
  with_probe.cancel()
  assert_true(!with_probe.is_active())

  let c1 = @ref.Ref(0)
  let c2 = @ref.Ref(0)
  let s1 = @JniRuntime.Subscription::new(fn() { c1.val = c1.val + 1 })
  let s2 = @JniRuntime.Subscription::new(fn() { c2.val = c2.val + 1 })
  let combined = @JniRuntime.Subscription::combine([s1, s2])
  assert_true(combined.is_active())
  s1.cancel()
  assert_true(combined.is_active())
  combined.cancel()
  assert_true(!combined.is_active())
  assert_eq(c1.val, 1)
  assert_eq(c2.val, 1)

  let t1 = @JniRuntime.on_timeout(10, fn() { () })
  assert_true(t1.is_active())
  t1.cancel()
  assert_true(!t1.is_active())
  t1.cancel()

  let t2 = @JniRuntime.on_timeout(-5, fn() { () }, once=false)
  assert_true(t2.is_active())
  t2.cancel()
  assert_true(!t2.is_active())
}

///|
test "MainLoopWaker coalesces wakes, tracks active, and closes via Subscription" {
  let wakes = @ref.Ref(0)
  let waker = @JniRuntime.MainLoopWaker::new(fn() { wakes.val = wakes.val + 1 })
  assert_true(waker.is_active())

  let mut i = 0
  while i < 100 {
    waker.wake()
    i = i + 1
  }
  assert_eq(@JniRuntime.drain_wakers(), 1)
  assert_eq(wakes.val, 1)
  assert_eq(@JniRuntime.drain_wakers(), 0)
  assert_eq(wakes.val, 1)

  waker.wake()
  assert_eq(@JniRuntime.drain_wakers(), 1)
  assert_eq(wakes.val, 2)

  let sub = waker.to_subscription()
  assert_true(sub.is_active())
  sub.cancel()
  assert_true(!sub.is_active())
  assert_true(!waker.is_active())
  sub.cancel()
  waker.close()

  waker.wake()
  assert_eq(@JniRuntime.drain_wakers(), 0)
  assert_eq(wakes.val, 2)
}

///|
test "MainThreadMarker and is_main_thread on host main thread" {
  assert_true(@JniRuntime.is_main_thread())
  let marker = @JniRuntime.MainThreadMarker::obtain()
  assert_true(marker is Some(_))
  let value = @JniRuntime.MainThreadMarker::run_on_main(fn(_mtm) { 42 })
  assert_eq(value, 42)
}

///|
test "async kit: sleep_ms, yield_now, with_timeout*, all_async, any_async, run_blocking" {
  @JniRuntime.prepare_async_thread()
  let failed : @ref.Ref[Error?] = @ref.Ref(None)
  @async.run_async_main(async fn() {
    try {
      @JniRuntime.yield_now()
      @JniRuntime.sleep_ms(1)

      let ok_opt = @JniRuntime.with_timeout_ms(200, async fn() {
        @JniRuntime.sleep_ms(5)
        99
      })
      assert_eq(ok_opt, Some(99))

      let timed_opt = @JniRuntime.with_timeout_ms(15, async fn() {
        @JniRuntime.sleep_ms(200)
        1
      })
      assert_eq(timed_opt, None)

      let ok_val = @JniRuntime.with_timeout(200, async fn() {
        @JniRuntime.yield_now()
        7
      })
      assert_eq(ok_val, 7)

      let mut saw_timeout = false
      ignore(
        @JniRuntime.with_timeout(15, async fn() {
          @JniRuntime.sleep_ms(200)
          1
        }),
      ) catch {
        e => saw_timeout = e.is_timeout()
      }
      assert_true(saw_timeout)

      let all_res = @JniRuntime.all_async(
        [
          async fn() {
            @JniRuntime.sleep_ms(5)
            10
          },
          async fn() {
            @JniRuntime.yield_now()
            20
          },
          async fn() {
            @JniRuntime.yield_now()
            30
          },
        ][:],
        max_concurrent=2,
      )
      assert_eq(all_res, [10, 20, 30])

      let any_res = @JniRuntime.any_async(
        [
          async fn() {
            @JniRuntime.sleep_ms(100)
            "slow"
          },
          async fn() {
            @JniRuntime.sleep_ms(5)
            "fast"
          },
        ][:],
      )
      assert_eq(any_res, "fast")

      let blocking_res = @JniRuntime.all_async(
        [
          async fn() {
            @JniRuntime.run_blocking(fn() {
              (!@JniRuntime.is_main_thread(), 11)
            })
          },
          async fn() {
            @JniRuntime.run_blocking(fn() {
              (!@JniRuntime.is_main_thread(), 22)
            })
          },
        ][:],
      )
      assert_eq(blocking_res, [(true, 11), (true, 22)])

      let mut saw_err = false
      ignore(
        @JniRuntime.run_blocking(fn() -> Int32 raise @JniRuntime.JniError {
          raise @JniRuntime.JniError::cancelled()
        }),
      ) catch {
        e => saw_err = e.is_cancelled()
      }
      assert_true(saw_err)

      let mtm_val = @JniRuntime.MainThreadMarker::run_on_main_async(fn(_mtm) {
        123
      })
      assert_eq(mtm_val, 123)
    } catch {
      e => failed.val = Some(e)
    }
  })
  match failed.val {
    Some(e) => raise e
    None => ()
  }
}

///|
async test "with_async_scope, AsyncScope, AsyncTask, AsyncQueue" {
  let q : @JniRuntime.AsyncQueue[Int32] = @JniRuntime.AsyncQueue::bounded(2)
  assert_true(q.try_put(1))
  assert_true(q.try_put(2))
  assert_true(!q.try_put(3))
  assert_eq(q.try_get(), Some(1))
  assert_eq(q.get(), 2)
  assert_eq(q.try_get(), None)

  let bg_done = @ref.Ref(false)
  let deferred = @ref.Ref(false)
  @JniRuntime.with_async_scope(async fn(scope) {
    scope.add_defer(fn() { deferred.val = true })
    let t1 = scope.spawn(async fn() {
      @JniRuntime.sleep_ms(5)
      21
    })
    let t2 = scope.spawn(async fn() {
      @JniRuntime.sleep_ms(50)
      99
    })
    scope.spawn_bg(async fn() {
      q.put(42)
      bg_done.val = true
    })
    assert_eq(t1.wait(), 21)
    assert_eq(t1.try_wait(), Some(21))
    t2.cancel()
  })
  assert_true(bg_done.val)
  assert_true(deferred.val)
  assert_eq(q.try_get(), Some(42))
  q.close()

  let uq : @JniRuntime.AsyncQueue[String] = @JniRuntime.AsyncQueue::unbounded()
  uq.put("hello")
  assert_eq(uq.get(), "hello")
  uq.close(clear=true)
}

///|
async test "all_async and any_async respect max_concurrent" {
  let active = @ref.Ref(0)
  let max_seen = @ref.Ref(0)
  let tasks : Array[async () -> Int32] = Array::makei(8, fn(i) {
    async fn() {
      active.val = active.val + 1
      if active.val > max_seen.val {
        max_seen.val = active.val
      }
      defer {
        active.val = active.val - 1
      }
      @JniRuntime.sleep_ms(5)
      i * 3
    }
  })
  let all_res = @JniRuntime.all_async(tasks[:], max_concurrent=2)
  assert_eq(all_res, [0, 3, 6, 9, 12, 15, 18, 21])
  assert_true(max_seen.val >= 1 && max_seen.val <= 2)

  active.val = 0
  max_seen.val = 0
  let any_tasks : Array[async () -> String] = Array::makei(6, fn(i) {
    async fn() {
      active.val = active.val + 1
      if active.val > max_seen.val {
        max_seen.val = active.val
      }
      defer {
        active.val = active.val - 1
      }
      if i < 2 {
        @JniRuntime.sleep_ms(5)
        fail("skip")
      }
      @JniRuntime.sleep_ms(if i == 3 { 1 } else { 30 })
      "ok-\{i}"
    }
  })
  let first = @JniRuntime.any_async(
    any_tasks[:],
    max_concurrent=2,
    allow_failure=true,
  )
  assert_eq(first, "ok-3")
  assert_true(max_seen.val >= 1 && max_seen.val <= 2)
}

///|
test "run_blocking propagates cancellation under with_timeout_opt and task_group" {
  @JniRuntime.prepare_async_thread()
  let failed : @ref.Ref[Error?] = @ref.Ref(None)
  @async.run_async_main(async fn() {
    try {
      let defer_ran = @ref.Ref(false)
      let timed_out = @async.with_timeout_opt(15, async fn() {
        defer {
          defer_ran.val = true
        }
        @JniRuntime.run_blocking(fn() {
          @JniHarness.sleep_ms(120)
          42
        })
      })
      assert_eq(timed_out, None)
      assert_true(defer_ran.val)

      let mut saw_timeout = false
      ignore(
        @JniRuntime.with_timeout(15, async fn() {
          @JniRuntime.run_blocking(fn() {
            @JniHarness.sleep_ms(120)
            99
          })
        }),
      ) catch {
        e => saw_timeout = e.is_timeout()
      }
      assert_true(saw_timeout)

      let task_defer_ran = @ref.Ref(false)
      let task_finished_normally = @ref.Ref(false)
      @async.with_task_group(async fn(tg) {
        let t = tg.spawn(async fn() {
          defer {
            task_defer_ran.val = true
          }
          let v = @JniRuntime.run_blocking(fn() {
            @JniHarness.sleep_ms(120)
            7
          })
          task_finished_normally.val = true
          v
        })
        @JniRuntime.sleep_ms(5)
        t.cancel()
      })
      assert_true(task_defer_ran.val)
      assert_true(!task_finished_normally.val)
      // Allow detached sleep_ms(120) workers to finish under GilLoop before exit.
      @JniRuntime.sleep_ms(150)
    } catch {
      e => failed.val = Some(e)
    }
  })
  match failed.val {
    Some(e) => raise e
    None => ()
  }
}
