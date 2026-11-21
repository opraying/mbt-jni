///|
test "slots round-trip" {
  let args = @JniRuntime.Args::make(5)
  args.set_i32(0, 42)
  args.set_i64(1, 99L)
  args.set_f32(2, 1.5)
  args.set_f64(3, 2.5)
  args.set_bool(4, true)
  assert_eq(args.get_i32(0), 42)
  assert_eq(args.get_i64(1), 99L)
  assert_true(args.get_f32(2) == 1.5)
  assert_true(args.get_f64(3) == 2.5)
  assert_eq(args.slots()[4], 1L)
}

///|
test "later slot does not clobber earlier" {
  let args = @JniRuntime.Args::make(2)
  args.set_i64(0, -1L)
  args.set_i32(1, 7)
  assert_eq(args.get_i64(0), -1L)
  assert_eq(args.get_i32(1), 7)
}

///|
test "reentered args do not share the outer buffer" {
  let cell = @JniRuntime.MemberCell::make(b"a", b"b", b"()V", false)
  let outer = cell.borrow_args(1)
  outer.set_i32(0, 7)
  let inner = cell.borrow_args(1)
  inner.set_i32(0, 9)
  assert_eq(outer.get_i32(0), 7)
  cell.release_args()
  cell.release_args()
  let again = cell.borrow_args(1)
  assert_eq(again.get_i32(0), 7)
  cell.release_args()
}
