///|
#borrow(buf)
extern "C" fn jni_bytes_check(
  buf : FixedArray[Byte],
  len : Int32,
  seed : Int32,
) -> Int32 = "jni_bytes_check"

///|
test "primitive arrays round trip" {
  if !@JniHarness.on_device() {
    return
  }
  match @JniRuntime.new_boolean_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src = b"\x01\x00"
      @JniRuntime.boolean_array_set(arr, 0, src)
      let dst : FixedArray[Byte] = FixedArray::make(2, b'\x00')
      @JniRuntime.boolean_array_get_into(arr, 0, dst)
      assert_true(dst[0] == b'\x01')
      assert_true(dst[1] == b'\x00')
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_byte_array(3) {
    None => assert_true(false)
    Some(arr) => {
      @JniRuntime.byte_array_set(arr, 0, b"\x02\x03\x04")
      let dst : FixedArray[Byte] = FixedArray::make(3, b'\x00')
      @JniRuntime.byte_array_get_into(arr, 0, dst)
      assert_true(dst[0] == b'\x02' && dst[1] == b'\x03' && dst[2] == b'\x04')
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_char_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src : FixedArray[UInt16] = FixedArray::make(2, 0)
      src[0] = 0x0041
      src[1] = 0x4E16
      @JniRuntime.char_array_set(arr, 0, src)
      let dst : FixedArray[UInt16] = FixedArray::make(2, 0)
      @JniRuntime.char_array_get(arr, 0, dst)
      assert_true(dst[0] == 0x0041 && dst[1] == 0x4E16)
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_short_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src : FixedArray[Int16] = FixedArray::make(2, 0)
      src[0] = -2
      src[1] = 9
      @JniRuntime.short_array_set(arr, 0, src)
      let dst : FixedArray[Int16] = FixedArray::make(2, 0)
      @JniRuntime.short_array_get(arr, 0, dst)
      assert_true(dst[0] == -2 && dst[1] == 9)
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_int_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src = FixedArray::make(2, 0)
      src[0] = -5
      src[1] = 11
      @JniRuntime.int_array_set(arr, 0, src)
      let dst = FixedArray::make(2, 0)
      @JniRuntime.int_array_get(arr, 0, dst)
      assert_true(dst[0] == -5 && dst[1] == 11)
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_long_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src = FixedArray::make(2, 0L)
      src[0] = -9L
      src[1] = 12L
      @JniRuntime.long_array_set(arr, 0, src)
      let dst = FixedArray::make(2, 0L)
      @JniRuntime.long_array_get(arr, 0, dst)
      assert_true(dst[0] == -9L && dst[1] == 12L)
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_float_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src : FixedArray[Float] = FixedArray::make(2, 0.0F)
      src[0] = 1.5F
      src[1] = -2.0F
      @JniRuntime.float_array_set(arr, 0, src)
      let dst : FixedArray[Float] = FixedArray::make(2, 0.0F)
      @JniRuntime.float_array_get(arr, 0, dst)
      assert_true(dst[0] == 1.5F && dst[1] == -2.0F)
      let _hold = arr
      ignore(_hold)
    }
  }
  match @JniRuntime.new_double_array(2) {
    None => assert_true(false)
    Some(arr) => {
      let src = FixedArray::make(2, 0.0)
      src[0] = 3.25
      src[1] = -4.5
      @JniRuntime.double_array_set(arr, 0, src)
      let dst = FixedArray::make(2, 0.0)
      @JniRuntime.double_array_get(arr, 0, dst)
      assert_true(dst[0] == 3.25 && dst[1] == -4.5)
      let _hold = arr
      ignore(_hold)
    }
  }
}

///|
test "one megabyte byte array round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let n = 1024 * 1024
  match @JniRuntime.new_byte_array(n) {
    None => assert_true(false)
    Some(arr) => {
      let src = Bytes::makei(n, i => ((3 + i) & 0xff).to_byte())
      let dst : FixedArray[Byte] = FixedArray::make(n, b'\x00')
      let start = @JniRuntime.mono_ns()
      @JniRuntime.byte_array_set(arr, 0, src)
      @JniRuntime.byte_array_get_into(arr, 0, dst)
      let elapsed = @JniRuntime.mono_ns() - start
      assert_true(jni_bytes_check(dst, n, 3) != 0)
      println("byte[1MB] round trip ns=" + elapsed.to_string())
      let _hold = arr
      ignore(_hold)
    }
  }
}

///|
test "object array get and set" {
  if !@JniHarness.on_device() {
    return
  }
  match @JniRuntime.find_class(b"java/lang/String") {
    None => assert_true(false)
    Some(cls) =>
      match @JniRuntime.jstring("a") {
        None => assert_true(false)
        Some(first) =>
          match @JniRuntime.jstring("b") {
            None => assert_true(false)
            Some(second) =>
              match @JniRuntime.new_object_array(cls, 2, None) {
                None => assert_true(false)
                Some(arr) => {
                  @JniRuntime.object_array_set(arr, 0, Some(first))
                  @JniRuntime.object_array_set(arr, 1, Some(second))
                  match @JniRuntime.object_array_get(arr, 0) {
                    None => assert_true(false)
                    Some(got) => assert_true(got.as_string() == "a")
                  }
                  match @JniRuntime.object_array_get(arr, 1) {
                    None => assert_true(false)
                    Some(got) => assert_true(got.as_string() == "b")
                  }
                  let _hold = (arr, first, second, cls)
                  ignore(_hold)
                }
              }
          }
      }
  }
}

///|
test "DirectBuffer round trip and Java ByteBuffer interop" {
  if !@JniHarness.on_device() {
    return
  }
  let buf = match @JniRuntime.DirectBuffer::alloc(16) {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(buf.capacity(), 16)
  assert_true(buf.address() != 0UL)
  assert_eq(@JniRuntime.direct_buffer_address(buf.as_jobject()), buf.address())
  assert_eq(@JniRuntime.direct_buffer_capacity(buf.as_jobject()), 16L)
  let is_direct = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"isDirect", b"()Z", false,
  )
  assert_true(
    is_direct.invoke_bool(buf.as_jobject(), @JniRuntime.Args::make(0)),
  )
  let src : Bytes = b"HelloNIO"
  assert_true(buf.write_bytes(4, src))
  assert_true(!buf.write_bytes(12, src))
  let get_at = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"get", b"(I)B", false,
  )
  let ga = get_at.borrow_args(1)
  ga.set_i32(0, 4)
  assert_eq(get_at.invoke_byte(buf.as_jobject(), ga), b'H')
  ga.set_i32(0, 11)
  assert_eq(get_at.invoke_byte(buf.as_jobject(), ga), b'O')
  get_at.release_args()
  let put_at = @JniRuntime.MemberCell::make(
    b"java/nio/ByteBuffer", b"put", b"(IB)Ljava/nio/ByteBuffer;", false,
  )
  let pa = put_at.borrow_args(2)
  pa.set_i32(0, 0)
  pa.set_byte(1, b'\x7F')
  ignore(put_at.invoke_obj(buf.as_jobject(), pa))
  put_at.release_args()
  let dst : FixedArray[Byte] = FixedArray::make(8, b'\x00')
  assert_true(buf.read_into_bytes(4, dst))
  assert_eq(Bytes::from_array(dst), b"HelloNIO")
  match buf.to_bytes(offset=0, len=1) {
    Some(single) => assert_eq(single[0], b'\x7F')
    None => assert_true(false)
  }
  match @JniRuntime.DirectBuffer::from_bytes(b"ABCD") {
    Some(fb) => {
      assert_eq(fb.to_bytes(), Some(b"ABCD"))
      let raw = @JniRuntime.new_direct_byte_buffer(fb.address(), 4L)
      match raw {
        Some(alias_buf) => {
          assert_true(
            @JniRuntime.direct_buffer_copy_from_bytes(alias_buf, 1L, b"xy"),
          )
          assert_eq(fb.to_bytes(), Some(b"AxyD"))
        }
        None => assert_true(false)
      }
    }
    None => assert_true(false)
  }
  assert_true(@JniRuntime.DirectBuffer::alloc(-1) is None)
  match @JniRuntime.DirectBuffer::alloc(0) {
    Some(empty_buf) => assert_eq(empty_buf.capacity(), 0)
    None => assert_true(false)
  }
  let sliced_src = b"0123456789"[2:7]
  match @JniRuntime.DirectBuffer::from_bytes_view(sliced_src) {
    Some(vb) => {
      assert_eq(vb.capacity(), 5)
      assert_eq(vb.to_bytes(), Some(b"23456"))
      assert_true(vb.write_bytes_view(1, b"abcdef"[2:5]))
      assert_eq(vb.to_bytes(), Some(b"2cde6"))
      assert_true(!vb.write_bytes_view(-1, sliced_src))
      assert_true(!vb.write_bytes_view(3, b"xyz"[0:3]))
    }
    None => assert_true(false)
  }
  let jba = @JniRuntime.JByteArray::of_bytes(b"\x10\x20\x30\x40"[1:4])
  assert_eq(jba[0], b'\x20')
  assert_eq(jba[2], b'\x40')
  jba[1] = b'\xff'
  assert_eq(jba[1], b'\xff')
  assert_eq(jba.to_bytes(), b"\x20\xff\x40")
  assert_eq(jba[1:3], b"\xff\x40")
  assert_eq(jba[:2], b"\x20\xff")
  assert_eq(jba[1:], b"\xff\x40")
  assert_eq(jba[-5:2], b"\x20\xff")
  assert_eq(jba[2:99], b"\x40")
  assert_eq(jba[2:1], b"")
}
