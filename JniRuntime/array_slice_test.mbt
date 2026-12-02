///|
test "DirectBuffer wrap and cursor helpers behave safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()
  assert_true(@JniRuntime.DirectBuffer::wrap(obj) is None)
  assert_true(@JniRuntime.DirectBuffer::alloc(16) is None)
  assert_eq(@JniRuntime.direct_buffer_position(obj), 0)
  assert_eq(@JniRuntime.direct_buffer_limit(obj), 0)
  assert_true(!@JniRuntime.direct_buffer_set_position_limit(obj, 0, 4))
  assert_true(!@JniRuntime.direct_buffer_set_position_limit(obj, -1, 4))
  assert_true(!@JniRuntime.direct_buffer_set_position_limit(obj, 5, 3))
}

///|
test "all 8 primitive array subrange slice ops guard bounds on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()

  // JBooleanArray
  let zarr = @JniRuntime.JBooleanArray::from_jobject(obj)
  let zdst : FixedArray[Bool] = [true, false, true]
  assert_eq(zarr.read_into(0, zdst), 0)
  assert_eq(zarr.read_into(-1, zdst), 0)
  assert_eq(zarr.read_into(0, zdst, dst_offset=-1), 0)
  assert_eq(zarr.read_into(0, zdst, dst_offset=3), 0)
  assert_eq(zarr.read_into(0, zdst, len=0), 0)
  assert_eq(zarr.read_into(0, zdst, len=-2), 0)
  assert_eq(zdst[0], true)
  assert_eq(zdst[1], false)
  assert_eq(zdst[2], true)
  assert_eq(zarr.write_from(0, zdst), 0)
  assert_eq(zarr.write_from(-1, zdst), 0)
  assert_eq(zarr.write_from(0, zdst, src_offset=3), 0)
  assert_eq(zarr.write_from(0, zdst, len=0), 0)

  // JByteArray
  let barr = @JniRuntime.JByteArray::from_jobject(obj)
  let bdst : FixedArray[Byte] = [b'\x11', b'\x22', b'\x33']
  assert_eq(barr.read_into_bytes(0, bdst), 0)
  assert_eq(barr.read_into_bytes(-1, bdst), 0)
  assert_eq(barr.read_into_bytes(0, bdst, dst_offset=3), 0)
  assert_eq(barr.read_into_bytes(0, bdst, len=0), 0)
  assert_eq(bdst[0], b'\x11')
  assert_eq(bdst[2], b'\x33')
  let view = b"abcdef"[1:4]
  assert_eq(barr.write_from_view(0, view), 0)
  assert_eq(barr.write_from_view(-1, view), 0)
  assert_eq(barr.write_from_view(0, b""[:]), 0)

  // JCharArray
  let carr = @JniRuntime.JCharArray::from_jobject(obj)
  let cdst : FixedArray[UInt16] = [0x0041, 0x0042]
  assert_eq(carr.read_into(0, cdst), 0)
  assert_eq(carr.read_into(-1, cdst), 0)
  assert_eq(carr.read_into(0, cdst, dst_offset=2), 0)
  assert_eq(carr.read_into(0, cdst, len=-1), 0)
  assert_eq(cdst[0], 0x0041)
  assert_eq(carr.write_from(0, cdst), 0)
  assert_eq(carr.write_from(-1, cdst), 0)
  assert_eq(carr.write_from(0, cdst, src_offset=2), 0)

  // JShortArray
  let sarr = @JniRuntime.JShortArray::from_jobject(obj)
  let sdst : FixedArray[Int16] = [-7, 9]
  assert_eq(sarr.read_into(0, sdst), 0)
  assert_eq(sarr.read_into(-1, sdst), 0)
  assert_eq(sarr.read_into(0, sdst, dst_offset=2), 0)
  assert_eq(sdst[0], -7)
  assert_eq(sarr.write_from(0, sdst), 0)
  assert_eq(sarr.write_from(0, sdst, src_offset=-1), 0)

  // JIntArray
  let iarr = @JniRuntime.JIntArray::from_jobject(obj)
  let idst : FixedArray[Int32] = [10, 20, 30]
  assert_eq(iarr.read_into(0, idst), 0)
  assert_eq(iarr.read_into(-1, idst), 0)
  assert_eq(iarr.read_into(0, idst, dst_offset=3), 0)
  assert_eq(iarr.read_into(0, idst, len=0), 0)
  assert_eq(idst[1], 20)
  assert_eq(iarr.write_from(0, idst), 0)
  assert_eq(iarr.write_from(0, idst, src_offset=3), 0)

  // JLongArray
  let jarr = @JniRuntime.JLongArray::from_jobject(obj)
  let jdst : FixedArray[Int64] = [100L, -200L]
  assert_eq(jarr.read_into(0, jdst), 0)
  assert_eq(jarr.read_into(-1, jdst), 0)
  assert_eq(jdst[1], -200L)
  assert_eq(jarr.write_from(0, jdst), 0)
  assert_eq(jarr.write_from(0, jdst, len=-5), 0)

  // JFloatArray
  let farr = @JniRuntime.JFloatArray::from_jobject(obj)
  let fdst : FixedArray[Float] = [1.25F, -2.5F]
  assert_eq(farr.read_into(0, fdst), 0)
  assert_eq(farr.read_into(-1, fdst), 0)
  assert_eq(fdst[0], 1.25F)
  assert_eq(farr.write_from(0, fdst), 0)
  assert_eq(farr.write_from(-1, fdst), 0)

  // JDoubleArray
  let darr = @JniRuntime.JDoubleArray::from_jobject(obj)
  let ddst : FixedArray[Double] = [3.5, -4.25]
  assert_eq(darr.read_into(0, ddst), 0)
  assert_eq(darr.read_into(-1, ddst), 0)
  assert_eq(ddst[0], 3.5)
  assert_eq(darr.write_from(0, ddst), 0)
  assert_eq(darr.write_from(0, ddst, src_offset=2), 0)
}

///|
test "primitive array single-element scalar FFI stubs on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()
  let zarr = @JniRuntime.JBooleanArray::from_jobject(obj)
  assert_eq(zarr[0], false)
  zarr[0] = true

  let barr = @JniRuntime.JByteArray::from_jobject(obj)
  assert_eq(barr[0], b'\x00')
  barr[0] = b'\x7F'

  let carr = @JniRuntime.JCharArray::from_jobject(obj)
  assert_eq(carr[0], 0)
  carr[0] = 0x0041

  let sarr = @JniRuntime.JShortArray::from_jobject(obj)
  assert_eq(sarr[0], 0)
  sarr[0] = -12

  let iarr = @JniRuntime.JIntArray::from_jobject(obj)
  assert_eq(iarr[0], 0)
  iarr[0] = 42

  let jarr = @JniRuntime.JLongArray::from_jobject(obj)
  assert_eq(jarr[0], 0L)
  jarr[0] = 99L

  let farr = @JniRuntime.JFloatArray::from_jobject(obj)
  assert_eq(farr[0], 0.0F)
  farr[0] = 1.5F

  let darr = @JniRuntime.JDoubleArray::from_jobject(obj)
  assert_eq(darr[0], 0.0)
  darr[0] = 2.5
}

///|
test "panic JIntArray get rejects negative index" {
  let obj = @JniRuntime.null_object()
  let iarr = @JniRuntime.JIntArray::from_jobject(obj)
  ignore(iarr[-1])
}

///|
test "panic JFloatArray set rejects negative index" {
  let obj = @JniRuntime.null_object()
  let farr = @JniRuntime.JFloatArray::from_jobject(obj)
  farr[-1] = 1.0F
}
