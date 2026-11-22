///|
fn perf_activity() -> @AndroidApp.Activity? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidApp.Activity::from_jobject(obj))
  }
}

///|
fn big(n : Int, mark : String) -> @JniUi.Node {
  @JniUi.column(
    "root",
    [
      @JniUi.edit("", fn(_s) { () }, key="draft"),
      @JniUi.button("add", fn() { () }, key="add"),
      @JniUi.list(
        n,
        fn(i) { i.to_string() },
        fn(i) { @JniUi.text(mark + i.to_string()) },
        key_name="rows",
      ),
    ],
  )
}

///|
test "ten thousand rows mount without building every row" {
  if !@JniHarness.on_device() {
    return
  }
  let failed = @ref.Ref(0)
  let done = @ref.Ref(0)
  let mounts : Array[Int64] = []
  let renders : Array[Int64] = []
  @JniRuntime.dispatch_main(fn() {
    match perf_activity() {
      None => failed.val = 1
      Some(activity) => {
        let mut n = 0
        while n < 7 {
          let t0 = @JniRuntime.mono_ns()
          let mounted = @JniUi.mount(activity, big(10000, "r"))
          let mount_one = @JniRuntime.mono_ns() - t0
          let t1 = @JniRuntime.mono_ns()
          mounted.rerender(big(10000, "s"))
          let render_one = @JniRuntime.mono_ns() - t1
          mounts.push(mount_one)
          renders.push(render_one)
          mounted.unmount()
          n = n + 1
        }
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 200 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  println("jni-ui mount_ns " + series(mounts))
  println("jni-ui rerender_ns " + series(renders))
  println("jni-ui mount_median " + median(mounts).to_string())
  println("jni-ui rerender_median " + median(renders).to_string())
  assert_eq(failed.val, 0)
  assert_true(done.val == 1)
  // 160 µs / 50 ms was one cold sample. The median of seven is the number that matters.
  // Emulators (arm64 google_apis, swiftshader, CheckJNI): API 33 mount 7.9 ms /
  // rerender 22 µs, API 35 8.5 ms / 23 µs. An API 26 image (below minSdk 33)
  // once missed the 30 ms mount budget; the budget is for supported devices.
  assert_true(median(mounts) < 30000000L)
  assert_true(median(renders) < 90000L)
}

///|
fn series(xs : Array[Int64]) -> String {
  let mut line = ""
  let mut i = 0
  while i < xs.length() {
    if i > 0 {
      line = line + " "
    }
    line = line + xs[i].to_string()
    i = i + 1
  }
  line
}

///|
fn median(xs : Array[Int64]) -> Int64 {
  if xs.length() == 0 {
    return 0L
  }
  let copy = []
  let mut i = 0
  while i < xs.length() {
    copy.push(xs[i])
    i = i + 1
  }
  i = 1
  while i < copy.length() {
    let v = copy[i]
    let mut j = i
    while j > 0 && copy[j - 1] > v {
      copy[j] = copy[j - 1]
      j = j - 1
    }
    copy[j] = v
    i = i + 1
  }
  copy[copy.length() / 2]
}
