///|
test "with_gil_released preserves value and propagates errors on host" {
  let v = @JniRuntime.with_gil_released(fn() { 42 })
  assert_eq(v, 42)
  let raised = try {
    ignore(@JniRuntime.with_gil_released(fn() -> Int raise { raise @JniRuntime.Missing }))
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
    ignore(arr.to_bytes_checked())
    ignore(@JniRuntime.JIntArray::of([1, 2, 3][:]))
    ignore(@JniRuntime.JLongArray::of([10L, 20L][:]))
    ignore(@JniRuntime.JFloatArray::of([(1.0 : Float)][:]))
    ignore(@JniRuntime.JDoubleArray::of([2.5][:]))
    ignore(@JniRuntime.JBooleanArray::of([true, false][:]))
  }
  ignore(check_sigs)
  if @JniRuntime.is_android() {
    let arr = @JniRuntime.JByteArray::of_bytes(slice)
    assert_eq(arr.to_bytes_checked(), b"\x01\x02")
  }
}
