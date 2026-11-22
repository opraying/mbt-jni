///|
test "promoted local ref outlives the frame" {
  if !@JniHarness.on_device() {
    return
  }
  let cell = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"valueOf",
    b"(I)Ljava/lang/String;",
    true,
  )
  let made = try {
    @JniRuntime.with_local_frame(8, fn() {
      let args = cell.borrow_args(1)
      args.set_i32(0, 7)
      let made = cell.invoke_static_local(args)
      cell.release_args()
      made.promote()
    })
  } catch {
    _ => None
  }
  match made {
    None => assert_true(false)
    Some(obj) => {
      assert_true(obj.as_string() == "7")
      let _hold = obj
      ignore(_hold)
    }
  }
}

///|
test "local frame does not grow the global table" {
  if !@JniHarness.on_device() {
    return
  }
  let cell = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"valueOf",
    b"(I)Ljava/lang/String;",
    true,
  )
  try {
    @JniRuntime.with_local_frame(4, fn() {
      let args = cell.borrow_args(1)
      args.set_i32(0, 0)
      ignore(cell.invoke_static_local(args))
      cell.release_args()
    })
  } catch {
    _ => ()
  }
  let before = @JniRuntime.live_globals()
  let mut i = 0
  while i < 1000 {
    try {
      let n = i
      @JniRuntime.with_local_frame(4, fn() {
        let args = cell.borrow_args(1)
        args.set_i32(0, n)
        ignore(cell.invoke_static_local(args))
        cell.release_args()
      })
    } catch {
      _ => ()
    }
    i = i + 1
  }
  assert_true(@JniRuntime.live_globals() == before)
}

///|
suberror FrameTestErr {
  Boom
}

///|
test "with_local_frame accepts non-raising variable and raising body" {
  if !@JniHarness.on_device() {
    return
  }
  let non_raising : () -> Int = fn() { 42 }
  let res = try {
    @JniRuntime.with_local_frame(8, non_raising)
  } catch {
    _ => -1
  }
  assert_eq(res, 42)
  let before = @JniRuntime.live_globals()
  let mut caught = false
  try {
    @JniRuntime.with_local_frame(8, () => {
      let cell = @JniRuntime.MemberCell::make(
        b"java/lang/String",
        b"valueOf",
        b"(I)Ljava/lang/String;",
        true,
      )
      let args = cell.borrow_args(1)
      args.set_i32(0, 99)
      ignore(cell.invoke_static_local(args))
      cell.release_args()
      raise FrameTestErr::Boom
    })
  } catch {
    FrameTestErr::Boom => caught = true
    _ => ()
  }
  assert_true(caught)
  assert_eq(@JniRuntime.live_globals(), before)
}
