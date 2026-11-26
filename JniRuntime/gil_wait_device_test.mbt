///|
fn busy(n : Int32) -> Int32 {
  let mut i = 0
  let mut a = 1
  while i < n {
    a = @JniRuntime.gil_touch(a + i)
    i = i + 1
  }
  a
}

///|
test "ui callbacks wait on the gil while async computes" {
  if !@JniHarness.on_device() {
    return
  }
  let done = @ref.Ref(0)
  let sink = @ref.Ref(0)
  @JniRuntime.gil_wait_reset()
  @JniRuntime.gil_wait_arm(true)
  @JniRuntime.run_async(fn() {
    let mut round = 0
    let mut acc = 0
    while round < 4 {
      acc = acc + busy(200000)
      round = round + 1
    }
    sink.val = acc
    done.val = 1
  })
  @JniHarness.sleep_ms(30)
  let mut posted = 0
  while posted < 40 && done.val == 0 {
    @JniRuntime.gil_ping()
    if posted % 8 == 0 {
      @JniRuntime.dispatch_main(fn() { () })
    }
    posted = posted + 1
  }
  let mut spins = 0
  while done.val == 0 && spins < 200 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  @JniRuntime.gil_wait_arm(false)
  let p50 = @JniRuntime.gil_wait_pct(50)
  let p99 = @JniRuntime.gil_wait_pct(99)
  let p100 = @JniRuntime.gil_wait_pct(100)
  println(
    "jni-gil n " +
    @JniRuntime.gil_wait_count().to_string() +
    " p50 " +
    p50.to_string() +
    " p99 " +
    p99.to_string() +
    " max " +
    p100.to_string(),
  )
  assert_true(@JniRuntime.gil_wait_count() > 0)
  assert_true(sink.val != 0)
}
