///|
#warnings("-deprecated")
test "with_gil_released preserves value and propagates errors on host" {
  assert_false(@JniRuntime.is_realtime_thread())
  let v = @JniRuntime.with_gil_released(fn() { 42 })
  assert_eq(v, 42)
  let raised = try {
    ignore(
      @JniRuntime.with_gil_released(fn() -> Int32 raise {
        raise @JniRuntime.Missing
      }),
    )
    false
  } catch {
    @JniRuntime.Missing => true
    _ => false
  }
  assert_true(raised)
}

///|
test "primitive array ArrayView and BytesView constructors typecheck cleanly and run on Android" {
  let bytes = b"\x00\x01\x02\x03"
  let slice = bytes[1:3]
  let check_sigs = fn() raise @JniRuntime.JniError {
    ignore(@JniRuntime.JByteArray::from_bytes_view(slice))
    let arr = @JniRuntime.JByteArray::of_bytes(slice)
    arr[0] = b'\x7f'
    ignore(arr[0])
    ignore(arr.to_bytes_checked())
    match @JniRuntime.DirectBuffer::from_bytes_view(slice) {
      Some(b) => ignore(b.write_bytes_view(0, slice))
      None => ()
    }
    ignore(@JniRuntime.JIntArray::of([1, 2, 3][:]))
    ignore(@JniRuntime.JLongArray::of([10L, 20L][:]))
    ignore(@JniRuntime.JFloatArray::of([(1.0 : Float)][:]))
    ignore(@JniRuntime.JDoubleArray::of([2.5][:]))
    ignore(@JniRuntime.JBooleanArray::of([true, false][:]))
  }
  ignore(check_sigs)
  if @JniRuntime.is_android() {
    let arr = @JniRuntime.JByteArray::of_bytes(slice)
    assert_eq(arr[0], b'\x01')
    assert_eq(arr[1], b'\x02')
    arr[1] = b'\xfe'
    assert_eq(arr[1], b'\xfe')
    assert_eq(arr.to_bytes_checked(), b"\x01\xfe")
    let buf = @JniRuntime.DirectBuffer::from_bytes_view(bytes[1:4]).unwrap()
    assert_eq(buf.to_bytes(), Some(b"\x01\x02\x03"))
    assert_true(buf.write_bytes_view(1, bytes[2:4]))
    assert_eq(buf.to_bytes(), Some(b"\x01\x02\x03"))
    assert_true(buf.write_bytes_view(0, b"xyzw"[1:3]))
    assert_eq(buf.to_bytes(), Some(b"yz\x03"))
  }
}

///|
test "exit_process and pin_override_fast symbols typecheck cleanly on host" {
  let exit_fn : (Int32) -> Unit = fn(code : Int32) {
    @JniRuntime.exit_process(code)
  }
  ignore(exit_fn)
  let handle = @JniRuntime.pin_override_fast((_host, _key, _args) => None, (
    _host,
    _key,
    _obj0,
    _a0,
    _a1,
    _a2,
    _a3,
    _a4,
  ) => 1)
  assert_true(handle != 0L)
  assert_eq(@JniRuntime.handler_count() > 0, true)
  @JniRuntime.drop_override(handle)
}

///|
test "on_application registers and replaces host closure cleanly" {
  let before = @JniRuntime.host_handles()
  @JniRuntime.on_application(on_create=fn(_app) { () })
  assert_eq(@JniRuntime.host_handles(), before + 1)
  @JniRuntime.on_application(on_low_memory=fn(_app) { () })
  assert_eq(@JniRuntime.host_handles(), before + 1)
}

///|
test "async activity result and permission waiters use 16-bit codes and clean up on dispatch/cancel" {
  let got_res : Ref[Int32] = { val: 0, }
  let c1 = @JniRuntime.alloc_activity_result_waiter(fn(res, _data) {
    got_res.val = res
  })
  assert_true(c1 >= 0x5F00 && c1 <= 0x7EFF)
  let c2 = @JniRuntime.alloc_activity_result_waiter(fn(_res, _data) { () })
  assert_true(c2 >= 0x5F00 && c2 <= 0x7EFF && c2 != c1)
  @JniRuntime.cancel_activity_result_waiter(c2)
  assert_false(@JniRuntime.dispatch_activity_result_host(c2, -1, None))
  assert_true(@JniRuntime.dispatch_activity_result_host(c1, -1, None))
  assert_eq(got_res.val, -1)
  assert_false(@JniRuntime.dispatch_activity_result_host(c1, 0, None))

  let perm_fired : Ref[Bool] = { val: false, }
  let p1 = @JniRuntime.alloc_permission_result_waiter(fn(_perms, _grants) {
    perm_fired.val = true
  })
  assert_true(p1 >= 0x5F00 && p1 <= 0x7EFF)
  let dummy = @JniRuntime.null_object()
  assert_true(@JniRuntime.dispatch_permission_result_host(p1, dummy, dummy))
  assert_true(perm_fired.val)
  assert_false(@JniRuntime.dispatch_permission_result_host(p1, dummy, dummy))

  let p2 = @JniRuntime.alloc_permission_result_waiter(fn(_perms, _grants) { () })
  @JniRuntime.cancel_permission_result_waiter(p2)
  assert_false(@JniRuntime.dispatch_permission_result_host(p2, dummy, dummy))
}
