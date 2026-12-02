///|
test "DirectBuffer wrap Java-owned ByteBuffer and cursor helpers" {
  if !@JniHarness.on_device() {
    return
  }
  let m_alloc_direct = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"allocateDirect", b"(I)Ljava/nio/ByteBuffer;", true,
  )
  let m_alloc_heap = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"allocate", b"(I)Ljava/nio/ByteBuffer;", true,
  )
  let m_slice = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"slice", b"()Ljava/nio/ByteBuffer;", false,
  )

  // Non-direct heap ByteBuffer and non-Buffer objects must return None.
  let heap_args = m_alloc_heap.borrow_args(1)
  heap_args.set_i32(0, 16)
  let heap_buf = m_alloc_heap.invoke_static_obj(heap_args)
  m_alloc_heap.release_args()
  match heap_buf {
    Some(hb) => assert_true(@JniRuntime.DirectBuffer::wrap(hb) is None)
    None => assert_true(false)
  }
  match @JniRuntime.jstring("not-a-buffer") {
    Some(s) => assert_true(@JniRuntime.DirectBuffer::wrap(s) is None)
    None => assert_true(false)
  }

  // Wrap Java-owned ByteBuffer.allocateDirect(32) without taking ownership.
  let dir_args = m_alloc_direct.borrow_args(1)
  dir_args.set_i32(0, 32)
  let java_dir = m_alloc_direct.invoke_static_obj(dir_args)
  m_alloc_direct.release_args()
  let jbuf = match java_dir {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  let wrapped = match @JniRuntime.DirectBuffer::wrap(jbuf) {
    Some(w) => w
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(wrapped.capacity(), 32)
  assert_true(wrapped.address() != 0UL)
  assert_eq(wrapped.position(), 0)
  assert_eq(wrapped.limit(), 32)
  assert_eq(@JniRuntime.direct_buffer_position(jbuf), 0)
  assert_eq(@JniRuntime.direct_buffer_limit(jbuf), 32)

  assert_true(wrapped.write_bytes(0, b"0123456789ABCDEF0123456789abcdef"))

  // Cursor shrinking and expanding transitions.
  assert_true(wrapped.set_position_limit(4, 12))
  assert_eq(wrapped.position(), 4)
  assert_eq(wrapped.limit(), 12)
  assert_eq(wrapped.remaining_bytes(), Some(b"456789AB"))

  // Expand past old limit (must raise limit before position).
  assert_true(wrapped.set_position_limit(16, 24))
  assert_eq(wrapped.position(), 16)
  assert_eq(wrapped.limit(), 24)
  assert_eq(wrapped.remaining_bytes(), Some(b"01234567"))

  // Shrink below old position.
  assert_true(@JniRuntime.direct_buffer_set_position_limit(jbuf, 2, 6))
  assert_eq(wrapped.position(), 2)
  assert_eq(wrapped.limit(), 6)
  assert_eq(wrapped.remaining_bytes(), Some(b"2345"))

  // Empty remaining window.
  assert_true(wrapped.set_position_limit(10, 10))
  assert_eq(wrapped.remaining_bytes(), Some(b""))

  // Invalid ranges return false without leaking a pending JNI exception.
  assert_true(!wrapped.set_position_limit(-1, 10))
  assert_true(!wrapped.set_position_limit(12, 8))
  assert_true(!wrapped.set_position_limit(0, 33))
  @JniRuntime.check_jni()

  // ByteBuffer.slice() produces a sub-window direct buffer.
  assert_true(wrapped.set_position_limit(10, 16))
  match m_slice.invoke_obj_0(jbuf) {
    Some(sliced_obj) =>
      match @JniRuntime.DirectBuffer::wrap(sliced_obj) {
        Some(sliced) => {
          assert_eq(sliced.capacity(), 6)
          assert_eq(sliced.remaining_bytes(), Some(b"ABCDEF"))
        }
        None => assert_true(false)
      }
    None => assert_true(false)
  }
  @JniRuntime.check_jni()
}

///|
test "zero-alloc single-element get and set across all 8 primitive arrays" {
  if !@JniHarness.on_device() {
    return
  }
  match @JniRuntime.JBooleanArray::make(3) {
    Some(arr) => {
      arr[0] = true
      arr[1] = false
      arr[2] = true
      assert_eq(arr[0], true)
      assert_eq(arr[1], false)
      assert_eq(arr[2], true)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JByteArray::make(3) {
    Some(arr) => {
      arr[0] = b'\x00'
      arr[1] = b'\x7F'
      arr[2] = b'\xFF'
      assert_eq(arr[0], b'\x00')
      assert_eq(arr[1], b'\x7F')
      assert_eq(arr[2], b'\xFF')
    }
    None => assert_true(false)
  }
  match @JniRuntime.JCharArray::make(3) {
    Some(arr) => {
      arr[0] = 0x0041
      arr[1] = 0x4E16
      arr[2] = 0xFFFF
      assert_eq(arr[0], 0x0041)
      assert_eq(arr[1], 0x4E16)
      assert_eq(arr[2], 0xFFFF)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JShortArray::make(3) {
    Some(arr) => {
      arr[0] = -32768
      arr[1] = 0
      arr[2] = 32767
      assert_eq(arr[0], -32768)
      assert_eq(arr[1], 0)
      assert_eq(arr[2], 32767)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JIntArray::make(3) {
    Some(arr) => {
      arr[0] = -2147483648
      arr[1] = 123456
      arr[2] = 2147483647
      assert_eq(arr[0], -2147483648)
      assert_eq(arr[1], 123456)
      assert_eq(arr[2], 2147483647)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JLongArray::make(3) {
    Some(arr) => {
      arr[0] = -9223372036854775808L
      arr[1] = 42L
      arr[2] = 9223372036854775807L
      assert_eq(arr[0], -9223372036854775808L)
      assert_eq(arr[1], 42L)
      assert_eq(arr[2], 9223372036854775807L)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JFloatArray::make(3) {
    Some(arr) => {
      arr[0] = -12.5F
      arr[1] = 0.0F
      arr[2] = 3.25F
      assert_eq(arr[0], -12.5F)
      assert_eq(arr[1], 0.0F)
      assert_eq(arr[2], 3.25F)
    }
    None => assert_true(false)
  }
  match @JniRuntime.JDoubleArray::make(3) {
    Some(arr) => {
      arr[0] = -1.75
      arr[1] = 0.0
      arr[2] = 99999.125
      assert_eq(arr[0], -1.75)
      assert_eq(arr[1], 0.0)
      assert_eq(arr[2], 99999.125)
    }
    None => assert_true(false)
  }
  @JniRuntime.check_jni()
}

///|
test "subrange slice read_into and write_from across all 8 primitive arrays" {
  if !@JniHarness.on_device() {
    return
  }

  // 1. JBooleanArray
  match @JniRuntime.JBooleanArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Bool] = [false, true, false, true, true]
      assert_eq(arr.write_from(2, src, src_offset=1, len=3), 3)
      let dst : FixedArray[Bool] = FixedArray::make(6, false)
      assert_eq(arr.read_into(2, dst, dst_offset=1, len=3), 3)
      assert_eq(dst[0], false)
      assert_eq(dst[1], true)
      assert_eq(dst[2], false)
      assert_eq(dst[3], true)
      assert_eq(dst[4], false)
      // Clamping past Java array end.
      assert_eq(arr.read_into(4, dst, dst_offset=0, len=10), 2)
      assert_eq(arr.read_into(10, dst), 0)
    }
    None => assert_true(false)
  }

  // 2. JByteArray
  match @JniRuntime.JByteArray::make(8) {
    Some(arr) => {
      let view = b"0123456789"[3:7]
      assert_eq(arr.write_from_view(2, view), 4)
      let dst : FixedArray[Byte] = FixedArray::make(6, b'\xAA')
      assert_eq(arr.read_into_bytes(2, dst, dst_offset=1, len=4), 4)
      assert_eq(dst[0], b'\xAA')
      assert_eq(dst[1], b'3')
      assert_eq(dst[2], b'4')
      assert_eq(dst[3], b'5')
      assert_eq(dst[4], b'6')
      assert_eq(dst[5], b'\xAA')
      // Clamping write_from_view past Java array end.
      assert_eq(arr.write_from_view(6, b"WXYZ"[:]), 2)
      assert_eq(arr[6], b'W')
      assert_eq(arr[7], b'X')
    }
    None => assert_true(false)
  }

  // 3. JCharArray
  match @JniRuntime.JCharArray::make(6) {
    Some(arr) => {
      let src : FixedArray[UInt16] = [10, 20, 30, 40, 50]
      assert_eq(arr.write_from(1, src, src_offset=2, len=3), 3)
      let dst : FixedArray[UInt16] = FixedArray::make(5, 0)
      assert_eq(arr.read_into(1, dst, dst_offset=2, len=3), 3)
      assert_eq(dst[2], 30)
      assert_eq(dst[3], 40)
      assert_eq(dst[4], 50)
    }
    None => assert_true(false)
  }

  // 4. JShortArray
  match @JniRuntime.JShortArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Int16] = [-1, -2, -3, -4]
      assert_eq(arr.write_from(2, src, src_offset=1, len=3), 3)
      let dst : FixedArray[Int16] = FixedArray::make(4, 0)
      assert_eq(arr.read_into(2, dst, dst_offset=1, len=2), 2)
      assert_eq(dst[1], -2)
      assert_eq(dst[2], -3)
    }
    None => assert_true(false)
  }

  // 5. JIntArray (including >= 64KB critical slice path)
  match @JniRuntime.JIntArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Int32] = [100, 200, 300, 400, 500]
      assert_eq(arr.write_from(1, src, src_offset=1, len=3), 3)
      let dst : FixedArray[Int32] = FixedArray::make(6, -1)
      assert_eq(arr.read_into(1, dst, dst_offset=2, len=3), 3)
      assert_eq(dst[1], -1)
      assert_eq(dst[2], 200)
      assert_eq(dst[3], 300)
      assert_eq(dst[4], 400)
      assert_eq(dst[5], -1)
    }
    None => assert_true(false)
  }
  let big_n = 20000 // 80KB > 64KB threshold
  match @JniRuntime.JIntArray::make(big_n + 16) {
    Some(big_arr) => {
      let src = FixedArray::makei(big_n + 8, i => i * 3 + 7)
      assert_eq(big_arr.write_from(8, src, src_offset=4, len=big_n), big_n)
      let dst = FixedArray::make(big_n + 8, 0)
      assert_eq(big_arr.read_into(8, dst, dst_offset=4, len=big_n), big_n)
      assert_eq(dst[4], src[4])
      assert_eq(dst[4 + big_n - 1], src[4 + big_n - 1])
    }
    None => assert_true(false)
  }

  // 6. JLongArray
  match @JniRuntime.JLongArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Int64] = [1L, 2L, 3L, 4L]
      assert_eq(arr.write_from(2, src, src_offset=1, len=2), 2)
      let dst : FixedArray[Int64] = FixedArray::make(5, 0L)
      assert_eq(arr.read_into(2, dst, dst_offset=1, len=2), 2)
      assert_eq(dst[1], 2L)
      assert_eq(dst[2], 3L)
    }
    None => assert_true(false)
  }

  // 7. JFloatArray
  match @JniRuntime.JFloatArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Float] = [0.5F, 1.5F, 2.5F, 3.5F]
      assert_eq(arr.write_from(1, src, src_offset=1, len=3), 3)
      let dst : FixedArray[Float] = FixedArray::make(5, 0.0F)
      assert_eq(arr.read_into(1, dst, dst_offset=1, len=3), 3)
      assert_eq(dst[1], 1.5F)
      assert_eq(dst[2], 2.5F)
      assert_eq(dst[3], 3.5F)
    }
    None => assert_true(false)
  }

  // 8. JDoubleArray
  match @JniRuntime.JDoubleArray::make(6) {
    Some(arr) => {
      let src : FixedArray[Double] = [1.25, 2.5, 3.75, 5.0]
      assert_eq(arr.write_from(2, src, src_offset=1, len=2), 2)
      let dst : FixedArray[Double] = FixedArray::make(4, 0.0)
      assert_eq(arr.read_into(2, dst, dst_offset=1, len=2), 2)
      assert_eq(dst[1], 2.5)
      assert_eq(dst[2], 3.75)
    }
    None => assert_true(false)
  }
  @JniRuntime.check_jni()
}

///|
test "GetPrimitiveArrayCritical zero-copy DirectBuffer blits" {
  if !@JniHarness.on_device() {
    return
  }

  // Byte array <-> DirectBuffer blit (subrange + zero-len + bounds).
  let jba = @JniRuntime.JByteArray::of_bytes(b"0123456789ABCDEF"[:])
  let dbuf = match @JniRuntime.DirectBuffer::alloc(24) {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  assert_true(jba.blit_to_direct_buffer(4, dbuf, 8, 6))
  assert_eq(dbuf.to_bytes(offset=8, len=6), Some(b"456789"))
  assert_true(jba.blit_to_direct_buffer(0, dbuf, 0, 0))
  assert_true(!jba.blit_to_direct_buffer(-1, dbuf, 0, 4))
  assert_true(!jba.blit_to_direct_buffer(14, dbuf, 0, 4))
  assert_true(!jba.blit_to_direct_buffer(0, dbuf, 22, 4))

  assert_true(dbuf.write_bytes(2, b"XYZ!"))
  assert_true(jba.blit_from_direct_buffer(10, dbuf, 2, 4))
  assert_eq(jba[10:14], b"XYZ!")
  assert_true(!jba.blit_from_direct_buffer(14, dbuf, 0, 4))

  // Large 128KB byte critical blit round-trip.
  let big_bytes = 131072
  match
    (
      @JniRuntime.JByteArray::make(big_bytes),
      @JniRuntime.DirectBuffer::alloc(big_bytes),
    ) {
    (Some(big_jba), Some(big_dbuf)) => {
      let seed = Bytes::makei(big_bytes, i => ((i * 7 + 13) & 0xFF).to_byte())
      assert_eq(big_jba.write_from_view(0, seed[:]), big_bytes)
      assert_true(big_jba.blit_to_direct_buffer(0, big_dbuf, 0, big_bytes))
      match @JniRuntime.JByteArray::make(big_bytes) {
        Some(big_jba2) => {
          assert_true(
            big_jba2.blit_from_direct_buffer(0, big_dbuf, 0, big_bytes),
          )
          assert_eq(big_jba2[0], seed[0])
          assert_eq(big_jba2[65537], seed[65537])
          assert_eq(big_jba2[big_bytes - 1], seed[big_bytes - 1])
        }
        None => assert_true(false)
      }
    }
    _ => assert_true(false)
  }

  // Float array <-> DirectBuffer blit (aligned + unaligned byte offset + overflow guard).
  let jfa = @JniRuntime.JFloatArray::of([1.5F, -2.25F, 3.75F, 42.0F, -0.125F])
  let fbuf = match @JniRuntime.DirectBuffer::alloc(32) {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  // Aligned byte offset = 4, copy 3 floats = 12 bytes.
  assert_true(jfa.blit_to_direct_buffer(1, fbuf, 4, 3))
  match @JniRuntime.JFloatArray::make(5) {
    Some(jfa_out) => {
      assert_true(jfa_out.blit_from_direct_buffer(2, fbuf, 4, 3))
      assert_eq(jfa_out[2], -2.25F)
      assert_eq(jfa_out[3], 3.75F)
      assert_eq(jfa_out[4], 42.0F)
    }
    None => assert_true(false)
  }

  // Unaligned byte offset = 2 (memcpy must be alignment-safe on ARMv7 too).
  assert_true(jfa.blit_to_direct_buffer(0, fbuf, 2, 4))
  match @JniRuntime.JFloatArray::make(4) {
    Some(jfa_unaligned) => {
      assert_true(jfa_unaligned.blit_from_direct_buffer(0, fbuf, 2, 4))
      assert_eq(jfa_unaligned[0], 1.5F)
      assert_eq(jfa_unaligned[1], -2.25F)
      assert_eq(jfa_unaligned[2], 3.75F)
      assert_eq(jfa_unaligned[3], 42.0F)
    }
    None => assert_true(false)
  }

  // Bounds and Int32*4 overflow checks.
  assert_true(jfa.blit_to_direct_buffer(0, fbuf, 0, 0))
  assert_true(!jfa.blit_to_direct_buffer(-1, fbuf, 0, 1))
  assert_true(!jfa.blit_to_direct_buffer(3, fbuf, 0, 3))
  assert_true(!jfa.blit_to_direct_buffer(0, fbuf, 24, 3))
  assert_true(!jfa.blit_to_direct_buffer(0, fbuf, 0, 0x4000_0000))
  assert_true(!jfa.blit_from_direct_buffer(0, fbuf, 0, 0x4000_0000))

  // Verify Java ByteBuffer.order(ByteOrder.nativeOrder()).getFloat(4) sees exact float.
  let m_native_order = @JniRuntime.MemberCell::make(
    b"java/nio/ByteOrder", b"nativeOrder", b"()Ljava/nio/ByteOrder;", true,
  )
  let m_set_order = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"order", b"(Ljava/nio/ByteOrder;)Ljava/nio/ByteBuffer;",
    false,
  )
  let m_get_float = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"getFloat", b"(I)F", false,
  )
  match m_native_order.invoke_static_obj(@JniRuntime.Args::make(0)) {
    Some(order_obj) => {
      assert_true(jfa.blit_to_direct_buffer(0, fbuf, 0, 4))
      let oargs = m_set_order.borrow_args(1)
      oargs.set_obj(0, order_obj)
      ignore(m_set_order.invoke_obj(fbuf.as_jobject(), oargs))
      @JniRuntime.keepalive(order_obj)
      m_set_order.release_args()
      let fargs = m_get_float.borrow_args(1)
      fargs.set_i32(0, 4)
      let got_f = m_get_float.invoke_f32(fbuf.as_jobject(), fargs)
      m_get_float.release_args()
      assert_eq(got_f, -2.25F)
    }
    None => assert_true(false)
  }

  @JniRuntime.check_jni()
}
