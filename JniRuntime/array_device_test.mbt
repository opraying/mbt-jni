///|
#borrow(buf)
extern "C" fn jni_bytes_fill(buf : Bytes, len : Int, seed : Int) -> Unit = "jni_bytes_fill"

///|
#borrow(buf)
extern "C" fn jni_bytes_check(buf : Bytes, len : Int, seed : Int) -> Int = "jni_bytes_check"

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
      let dst = Bytes::make(2, b'\x00')
      @JniRuntime.boolean_array_get(arr, 0, dst)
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
      let dst = Bytes::make(3, b'\x00')
      @JniRuntime.byte_array_get(arr, 0, dst)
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
      let src = Bytes::make(n, b'\x00')
      let dst = Bytes::make(n, b'\x00')
      jni_bytes_fill(src, n, 3)
      let start = @JniRuntime.mono_ns()
      @JniRuntime.byte_array_set(arr, 0, src)
      @JniRuntime.byte_array_get(arr, 0, dst)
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
    Some(cls) => {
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
}
