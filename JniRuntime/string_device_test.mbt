///|
test "new_string length" {
  if !@JniHarness.on_device() {
    return
  }
  let n = match @JniRuntime.new_string(b"moon") {
    None => -1
    Some(text) => {
      let length_of = @JniRuntime.lookup_member(
        b"java/lang/String",
        b"length",
        b"()I",
        false,
      )
      let args = @JniRuntime.Args::make(0)
      length_of.invoke_i32(text, args)
    }
  }
  assert_eq(n, 4)
}
///|
/// `Args::set_string` passes a local ref and `drop_locals` deletes it: many
/// calls in one native frame neither overflow the local table nor leave
/// global refs behind, and `None` is a Java null.
test "set_string locals are deleted after the call" {
  if !@JniHarness.on_device() {
    return
  }
  let value_of = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"valueOf",
    b"(Ljava/lang/Object;)Ljava/lang/String;",
    true,
  )
  let before = @JniRuntime.live_globals()
  let mut total = 0
  for i in 0..<100000 {
    let args = value_of.borrow_args(1)
    args.set_string(0, "moon" + (i % 10).to_string())
    let out = value_of.invoke_static_obj(args)
    args.drop_locals()
    value_of.release_args()
    match out {
      Some(text) => total = total + text.as_string().length()
      None => ()
    }
  }
  assert_eq(total, 500000)
  let args = value_of.borrow_args(1)
  args.set_string_opt(0, None)
  let null_text = value_of.invoke_static_obj(args)
  args.drop_locals()
  value_of.release_args()
  assert_eq(null_text.map(fn(t) { t.as_string() }), Some("null"))
  // Results above are GC-tracked; only the in-flight ones may remain.
  assert_true(@JniRuntime.live_globals() - before < 100)
}
