///|
fn keyed_activity() -> @AndroidApp.Activity? {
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
fn keyed_column(
  n : Int32,
  insert : Int32,
  drop : Int32,
  flip : Bool,
) -> @JniUi.Node {
  let kids : Array[@JniUi.Node] = []
  let mut i = 0
  while i < n {
    if !flip && i == insert {
      kids.push(@JniUi.text("NEW", key="new"))
    }
    if i != drop {
      let label = "t" + i.to_string()
      let key = "k" + i.to_string()
      kids.push(@JniUi.text(label, key~))
    }
    i = i + 1
  }
  if flip {
    let rev : Array[@JniUi.Node] = []
    let mut j = kids.length() - 1
    while j >= 0 {
      rev.push(kids[j])
      j = j - 1
    }
    @JniUi.column("root", rev)
  } else {
    @JniUi.column("root", kids)
  }
}

///|
fn run_keyed(kind : Int32) -> Int32 {
  let calls = @ref.Ref(-1)
  let done = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    match keyed_activity() {
      None => ()
      Some(activity) => {
        let mounted = @JniUi.mount(activity, keyed_column(50, -1, -1, false))
        @JniRuntime.call_reset()
        if kind == 0 {
          mounted.rerender(keyed_column(50, 25, -1, false))
        } else if kind == 1 {
          mounted.rerender(keyed_column(50, -1, 10, false))
        } else {
          mounted.rerender(keyed_column(50, -1, -1, true))
        }
        calls.val = @JniRuntime.call_count()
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
  calls.val
}

///|
test "keyed insert does not rebuild the siblings" {
  if !@JniHarness.on_device() || @JniRuntime.call_count() < 0 {
    return
  }
  let calls = run_keyed(0)
  println("jni-ui insert_calls " + calls.to_string())
  assert_true(calls >= 1)
  assert_true(calls <= 12)
}

///|
test "keyed delete removes one view" {
  if !@JniHarness.on_device() || @JniRuntime.call_count() < 0 {
    return
  }
  let calls = run_keyed(1)
  println("jni-ui delete_calls " + calls.to_string())
  assert_true(calls >= 1)
  assert_true(calls <= 8)
}

///|
test "keyed reverse reorders without rebuilding" {
  if !@JniHarness.on_device() || @JniRuntime.call_count() < 0 {
    return
  }
  let calls = run_keyed(2)
  println("jni-ui reverse_calls " + calls.to_string())
  assert_true(calls >= 1)
  assert_true(calls < 80)
}
