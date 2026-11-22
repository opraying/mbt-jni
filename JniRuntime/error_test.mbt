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
  let wr : @JniRuntime.WeakRef[@JniRuntime.JObject] = @JniRuntime.WeakRef::new(obj)
  assert_true(wr.is_cleared())
  assert_true(wr.get() is None)
}

///|
test "Subscription cancel is idempotent and tracks active state" {
  let count : Ref[Int] = { val: 0 }
  let sub = @JniRuntime.Subscription::new(fn() { count.val = count.val + 1 })
  assert_true(sub.is_active())
  sub.cancel()
  assert_true(!sub.is_active())
  assert_eq(count.val, 1)
  sub.cancel()
  assert_true(!sub.is_active())
  assert_eq(count.val, 1)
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
async test "async kit: sleep_ms, yield_now, with_timeout*, all_async, any_async, run_blocking" {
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
  try {
    ignore(
      @JniRuntime.with_timeout(15, async fn() {
        @JniRuntime.sleep_ms(200)
        1
      }),
    )
  } catch {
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
  try {
    ignore(
      @JniRuntime.run_blocking(fn() -> Int raise @JniRuntime.JniError {
        raise @JniRuntime.JniError::cancelled()
      }),
    )
  } catch {
    e => saw_err = e.is_cancelled()
  }
  assert_true(saw_err)

  let mtm_val = @JniRuntime.MainThreadMarker::run_on_main_async(fn(_mtm) { 123 })
  assert_eq(mtm_val, 123)
}