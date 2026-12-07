///|
/// Kinds shared with `array.c`: 0 Z, 1 B, 2 C, 3 S, 4 I, 5 J, 6 F, 7 D.
///
/// `get` / `set` copy a region. A region of 64KB or more is copied with
/// `GetPrimitiveArrayCritical`. That pin must not call other JNI and must
/// not be held while the GIL is released; the C side copies and releases
/// before it does anything else.

///|
extern "C" fn jni_mono_ns() -> Int64 = "jni_mono_ns"

///|
extern "C" fn jni_ffi_nop() -> Unit = "jni_ffi_nop"

///|
#borrow(array_obj)
extern "C" fn jni_array_length(array_obj : JObject) -> Int32 = "jni_array_length"

///|
/// Length of any Java primitive or object array (`GetArrayLength`).
pub fn array_length(array_obj : JObject) -> Int32 {
  jni_array_length(array_obj)
}

///|
extern "C" fn jni_new_prim_array(kind : Int32, len : Int32) -> NullableObject = "jni_new_prim_array"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : Bytes,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_bytes"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_u8(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Byte],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_u8"

///|
#borrow(array_obj)
extern "C" fn jni_byte_array_read_new(
  array_obj : JObject,
  start : Int32,
  len : Int32,
) -> Bytes = "jni_byte_array_read_new"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : Bytes,
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_bytes_slice"

///|
#borrow(array_obj)
extern "C" fn jni_byte_array_get_one(
  array_obj : JObject,
  index : Int32,
) -> Int32 = "jni_byte_array_get_one"

///|
#borrow(array_obj)
extern "C" fn jni_byte_array_set_one(
  array_obj : JObject,
  index : Int32,
  value : Int32,
) -> Unit = "jni_byte_array_set_one"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_bool(
  array_obj : JObject,
  index : Int32,
) -> Int32 = "jni_prim_array_get_one_bool"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_bool(
  array_obj : JObject,
  index : Int32,
  value : Int32,
) -> Unit = "jni_prim_array_set_one_bool"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_char(
  array_obj : JObject,
  index : Int32,
) -> Int32 = "jni_prim_array_get_one_char"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_char(
  array_obj : JObject,
  index : Int32,
  value : Int32,
) -> Unit = "jni_prim_array_set_one_char"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_short(
  array_obj : JObject,
  index : Int32,
) -> Int32 = "jni_prim_array_get_one_short"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_short(
  array_obj : JObject,
  index : Int32,
  value : Int32,
) -> Unit = "jni_prim_array_set_one_short"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_int(
  array_obj : JObject,
  index : Int32,
) -> Int32 = "jni_prim_array_get_one_int"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_int(
  array_obj : JObject,
  index : Int32,
  value : Int32,
) -> Unit = "jni_prim_array_set_one_int"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_long(
  array_obj : JObject,
  index : Int32,
) -> Int64 = "jni_prim_array_get_one_long"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_long(
  array_obj : JObject,
  index : Int32,
  value : Int64,
) -> Unit = "jni_prim_array_set_one_long"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_float(
  array_obj : JObject,
  index : Int32,
) -> Float = "jni_prim_array_get_one_float"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_float(
  array_obj : JObject,
  index : Int32,
  value : Float,
) -> Unit = "jni_prim_array_set_one_float"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_get_one_double(
  array_obj : JObject,
  index : Int32,
) -> Double = "jni_prim_array_get_one_double"

///|
#borrow(array_obj)
extern "C" fn jni_prim_array_set_one_double(
  array_obj : JObject,
  index : Int32,
  value : Double,
) -> Unit = "jni_prim_array_set_one_double"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_bytes(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : Bytes,
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_bytes"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_u8(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Byte],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_u8"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_u16(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[UInt16],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_u16"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_i16(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int16],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_i16"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_i32(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int32],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_i32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_i64(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int64],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_i64"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_f32(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Float],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_f32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_slice_f64(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Double],
  buf_offset : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_slice_f64"

///|
#borrow(array_obj, buf_obj)
extern "C" fn jni_prim_array_blit_direct_buffer(
  array_obj : JObject,
  kind : Int32,
  arr_offset : Int32,
  buf_obj : JObject,
  buf_byte_offset : Int32,
  elem_count : Int32,
  to_buf : Int32,
) -> Int32 = "jni_prim_array_blit_direct_buffer"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i32(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int32],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_i32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i64(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int64],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_i64"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_f32(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Float],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_f32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_f64(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Double],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_f64"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_u16(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[UInt16],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_u16"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i16(
  array_obj : JObject,
  kind : Int32,
  start : Int32,
  buf : FixedArray[Int16],
  len : Int32,
  store : Int32,
) -> Int32 = "jni_array_region_i16"

///|
#borrow(cls, init_obj)
extern "C" fn jni_new_object_array(
  cls : JObject,
  len : Int32,
  init_obj : JObject,
) -> NullableObject = "jni_new_object_array"

///|
#borrow(array_obj)
extern "C" fn jni_object_array_get(
  array_obj : JObject,
  index : Int32,
) -> NullableObject = "jni_object_array_get"

///|
#borrow(array_obj, value)
extern "C" fn jni_object_array_set(
  array_obj : JObject,
  index : Int32,
  value : JObject,
) -> Unit = "jni_object_array_set"

///|
/// `CLOCK_MONOTONIC` in nanoseconds. For benchmarks.
pub fn mono_ns() -> Int64 {
  jni_mono_ns()
}

///|
/// Empty native C FFI call. For FFI boundary overhead microbenchmarks.
pub fn ffi_nop() -> Unit {
  jni_ffi_nop()
}

///|
/// `NewBooleanArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_boolean_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(0, len))
}

///|
/// `NewByteArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_byte_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(1, len))
}

///|
/// `NewCharArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_char_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(2, len))
}

///|
/// `NewShortArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_short_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(3, len))
}

///|
/// `NewIntArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_int_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(4, len))
}

///|
/// `NewLongArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_long_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(5, len))
}

///|
/// `NewFloatArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_float_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(6, len))
}

///|
/// `NewDoubleArray(len)`. `None` when the JVM cannot allocate it.
pub fn new_double_array(len : Int32) -> JObject? {
  adopt_object(jni_new_prim_array(7, len))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetBooleanArrayRegion`; a critical section for large in-bounds copies).
#deprecated("Mutating immutable Bytes is unsound; use boolean_array_get_into with FixedArray[Byte] instead.")
pub fn boolean_array_get(
  array_obj : JObject,
  start : Int32,
  buf : Bytes,
) -> Unit {
  ignore(jni_array_region(array_obj, 0, start, buf, buf.length(), 0))
}

///|
/// Copies the Java `boolean[]`, from index `start`, into mutable `buf` (`0` or `1` per byte).
pub fn boolean_array_get_into(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Byte],
) -> Unit {
  ignore(jni_array_region_u8(array_obj, 0, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetBooleanArrayRegion`; a critical section for large in-bounds copies).
pub fn boolean_array_set(
  array_obj : JObject,
  start : Int32,
  buf : Bytes,
) -> Unit {
  ignore(jni_array_region(array_obj, 0, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetByteArrayRegion`; a critical section for large in-bounds copies).
#deprecated("Mutating immutable Bytes is unsound; use byte_array_get_into with FixedArray[Byte] or JByteArray::to_bytes instead.")
pub fn byte_array_get(array_obj : JObject, start : Int32, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 1, start, buf, buf.length(), 0))
}

///|
/// Copies the Java `byte[]`, from index `start`, into mutable `buf`.
pub fn byte_array_get_into(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Byte],
) -> Unit {
  ignore(jni_array_region_u8(array_obj, 1, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetByteArrayRegion`; a critical section for large in-bounds copies).
pub fn byte_array_set(array_obj : JObject, start : Int32, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 1, start, buf, buf.length(), 1))
}

///|
/// Copies `view` directly from its backing `Bytes` slice into the Java array
/// starting at `start` without allocating an intermediate `Bytes`.
pub fn byte_array_set_view(
  array_obj : JObject,
  start : Int32,
  view : BytesView,
) -> Unit {
  if view.length() == 0 {
    return
  }
  ignore(
    jni_array_region_slice(
      array_obj,
      1,
      start,
      view.data(),
      view.start_offset(),
      view.length(),
      1,
    ),
  )
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetCharArrayRegion`; a critical section for large in-bounds copies).
pub fn char_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[UInt16],
) -> Unit {
  ignore(jni_array_region_u16(array_obj, 2, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetCharArrayRegion`; a critical section for large in-bounds copies).
pub fn char_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[UInt16],
) -> Unit {
  ignore(jni_array_region_u16(array_obj, 2, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetShortArrayRegion`; a critical section for large in-bounds copies).
pub fn short_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int16],
) -> Unit {
  ignore(jni_array_region_i16(array_obj, 3, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetShortArrayRegion`; a critical section for large in-bounds copies).
pub fn short_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int16],
) -> Unit {
  ignore(jni_array_region_i16(array_obj, 3, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetIntArrayRegion`; a critical section for large in-bounds copies).
pub fn int_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int32],
) -> Unit {
  ignore(jni_array_region_i32(array_obj, 4, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetIntArrayRegion`; a critical section for large in-bounds copies).
pub fn int_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int32],
) -> Unit {
  ignore(jni_array_region_i32(array_obj, 4, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetLongArrayRegion`; a critical section for large in-bounds copies).
pub fn long_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int64],
) -> Unit {
  ignore(jni_array_region_i64(array_obj, 5, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetLongArrayRegion`; a critical section for large in-bounds copies).
pub fn long_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Int64],
) -> Unit {
  ignore(jni_array_region_i64(array_obj, 5, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetFloatArrayRegion`; a critical section for large in-bounds copies).
pub fn float_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Float],
) -> Unit {
  ignore(jni_array_region_f32(array_obj, 6, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetFloatArrayRegion`; a critical section for large in-bounds copies).
pub fn float_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Float],
) -> Unit {
  ignore(jni_array_region_f32(array_obj, 6, start, buf, buf.length(), 1))
}

///|
/// Copies the Java array, from index `start`, into all of `buf`
/// (`GetDoubleArrayRegion`; a critical section for large in-bounds copies).
pub fn double_array_get(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Double],
) -> Unit {
  ignore(jni_array_region_f64(array_obj, 7, start, buf, buf.length(), 0))
}

///|
/// Copies all of `buf` into the Java array from index `start`
/// (`SetDoubleArrayRegion`; a critical section for large in-bounds copies).
pub fn double_array_set(
  array_obj : JObject,
  start : Int32,
  buf : FixedArray[Double],
) -> Unit {
  ignore(jni_array_region_f64(array_obj, 7, start, buf, buf.length(), 1))
}

///|
/// `NewObjectArray(len, cls, init)`. Prefer `JObjectArray::make`.
pub fn new_object_array(
  cls : JObject,
  len : Int32,
  init : JObject?,
) -> JObject? {
  let init_obj = match init {
    Some(obj) => obj
    None => null_object()
  }
  let made = jni_new_object_array(cls, len, init_obj)
  let _hold = init_obj
  ignore(_hold)
  adopt_object(made)
}

///|
/// `GetObjectArrayElement(array_obj, index)`. Prefer `JObjectArray` indexing.
pub fn object_array_get(array_obj : JObject, index : Int32) -> JObject? {
  adopt_object(jni_object_array_get(array_obj, index))
}

///|
/// `SetObjectArrayElement(array_obj, index, value)`. Prefer `JObjectArray` indexing.
pub fn object_array_set(
  array_obj : JObject,
  index : Int32,
  value : JObject?,
) -> Unit {
  match value {
    Some(obj) => {
      jni_object_array_set(array_obj, index, obj)
      let _hold = obj
      ignore(_hold)
    }
    None => jni_object_array_set(array_obj, index, null_object())
  }
}

///|
extern "C" fn jni_new_direct_byte_buffer(
  addr : UInt64,
  capacity : Int64,
) -> NullableObject = "jni_new_direct_byte_buffer"

///|
extern "C" fn jni_alloc_direct_buffer(capacity : Int64) -> NullableObject = "jni_alloc_direct_buffer"

///|
#borrow(buf_obj)
extern "C" fn jni_direct_buffer_address(buf_obj : JObject) -> UInt64 = "jni_direct_buffer_address"

///|
#borrow(buf_obj)
extern "C" fn jni_direct_buffer_capacity(buf_obj : JObject) -> Int64 = "jni_direct_buffer_capacity"

///|
#borrow(buf_obj, bytes)
extern "C" fn jni_direct_buffer_copy_bytes(
  buf_obj : JObject,
  offset : Int64,
  bytes : Bytes,
  bytes_start : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_direct_buffer_copy_bytes"

///|
#borrow(buf_obj, bytes)
extern "C" fn jni_direct_buffer_copy_u8(
  buf_obj : JObject,
  offset : Int64,
  bytes : FixedArray[Byte],
  bytes_start : Int32,
  len : Int32,
  store : Int32,
) -> Int32 = "jni_direct_buffer_copy_u8"

///|
#borrow(buf_obj, out_ok)
extern "C" fn jni_direct_buffer_read_new(
  buf_obj : JObject,
  offset : Int64,
  len : Int32,
  out_ok : FixedArray[Int32],
) -> Bytes = "jni_direct_buffer_read_new"

///|
/// Wraps caller-owned native memory (`NewDirectByteBuffer`). The caller
/// guarantees the memory outlives the returned Java `ByteBuffer` and all slices.
pub fn new_direct_byte_buffer(addr : UInt64, capacity : Int64) -> JObject? {
  adopt_object(jni_new_direct_byte_buffer(addr, capacity))
}

///|
/// `GetDirectBufferAddress`. Returns `0UL` when `buf` is not a direct buffer.
pub fn direct_buffer_address(buf : JObject) -> UInt64 {
  jni_direct_buffer_address(buf)
}

///|
/// `GetDirectBufferCapacity`. Returns `-1L` when `buf` is not a direct buffer.
pub fn direct_buffer_capacity(buf : JObject) -> Int64 {
  jni_direct_buffer_capacity(buf)
}

///|
let m_buffer_position : MemberCell = MemberCell::make(
  b"java/nio/Buffer", b"position", b"()I", false,
)

///|
let m_buffer_limit : MemberCell = MemberCell::make(
  b"java/nio/Buffer", b"limit", b"()I", false,
)

///|
let m_buffer_set_position : MemberCell = MemberCell::make(
  b"java/nio/Buffer", b"position", b"(I)Ljava/nio/Buffer;", false,
)

///|
let m_buffer_set_limit : MemberCell = MemberCell::make(
  b"java/nio/Buffer", b"limit", b"(I)Ljava/nio/Buffer;", false,
)

///|
/// Returns `Buffer.position()` for a Java `java.nio.Buffer` (or `0` on host).
pub fn direct_buffer_position(buf : JObject) -> Int32 {
  if !is_android() {
    return 0
  }
  m_buffer_position.invoke_i32_0(buf)
}

///|
/// Returns `Buffer.limit()` for a Java `java.nio.Buffer` (or `0` on host).
pub fn direct_buffer_limit(buf : JObject) -> Int32 {
  if !is_android() {
    return 0
  }
  m_buffer_limit.invoke_i32_0(buf)
}

///|
/// Updates `Buffer.limit(limit)` then `Buffer.position(position)` on a Java `java.nio.Buffer`.
/// Returns `false` if `position < 0`, `limit < position`, `limit` exceeds capacity, or on host.
pub fn direct_buffer_set_position_limit(
  buf : JObject,
  position : Int32,
  limit : Int32,
) -> Bool {
  if !is_android() || position < 0 || limit < position {
    return false
  }
  let cap = jni_direct_buffer_capacity(buf)
  if cap >= 0L && limit.to_int64() > cap {
    return false
  }
  match m_buffer_set_limit.invoke_obj_i32(buf, limit) {
    None => {
      if jni_failed() != 0 {
        ignore(jni_take_exception())
      }
      return false
    }
    Some(_) => ()
  }
  if jni_failed() != 0 {
    ignore(jni_take_exception())
    return false
  }
  match m_buffer_set_position.invoke_obj_i32(buf, position) {
    None => {
      if jni_failed() != 0 {
        ignore(jni_take_exception())
      }
      return false
    }
    Some(_) => ()
  }
  if jni_failed() != 0 {
    ignore(jni_take_exception())
    return false
  }
  true
}

///|
/// Copies `len` bytes from `src[src_start..]` into a direct `ByteBuffer` at `offset` (`memcpy`).
pub fn direct_buffer_copy_from_bytes(
  buf : JObject,
  offset : Int64,
  src : Bytes,
  src_start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => src.length() - src_start
  }
  jni_direct_buffer_copy_bytes(buf, offset, src, src_start, n, 1) == 0
}

///|
/// Copies `len` bytes from a direct `ByteBuffer` at `offset` into `dst[dst_start..]` (`memcpy`).
#deprecated("Mutating immutable Bytes is unsound; use direct_buffer_copy_to_fixed_bytes or DirectBuffer::to_bytes instead.")
pub fn direct_buffer_copy_to_bytes(
  buf : JObject,
  offset : Int64,
  dst : Bytes,
  dst_start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => dst.length() - dst_start
  }
  jni_direct_buffer_copy_bytes(buf, offset, dst, dst_start, n, 0) == 0
}

///|
/// Copies `len` bytes from a direct `ByteBuffer` at `offset` into mutable `dst[dst_start..]` (`memcpy`).
pub fn direct_buffer_copy_to_fixed_bytes(
  buf : JObject,
  offset : Int64,
  dst : FixedArray[Byte],
  dst_start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => dst.length() - dst_start
  }
  jni_direct_buffer_copy_u8(buf, offset, dst, dst_start, n, 0) == 0
}

///|
/// Safe owned native-backed direct `java.nio.ByteBuffer`.
/// Backing `malloc`/`calloc` storage is freed on `MbtHandler`'s `PhantomReference`
/// reaper only after both this handle and all Java references to the `ByteBuffer`
/// have been collected.
pub struct DirectBuffer {
  obj : JObject
  addr : UInt64
  cap : Int32
}

///|
/// Allocates a zeroed native buffer of `capacity` bytes and wraps it in a direct `ByteBuffer`.
pub fn DirectBuffer::alloc(capacity : Int32) -> DirectBuffer? {
  if capacity < 0 || !is_android() {
    return None
  }
  match adopt_object(jni_alloc_direct_buffer(capacity.to_int64())) {
    None => None
    Some(obj) => {
      let addr = jni_direct_buffer_address(obj)
      if addr == 0UL {
        None
      } else {
        Some({ obj, addr, cap: capacity, })
      }
    }
  }
}

///|
/// Wraps an existing Java-owned direct `java.nio.ByteBuffer` (such as from
/// `MediaCodec`, `Camera2` `Image.Plane`, `AudioRecord`, or `FileChannel`)
/// without taking ownership of its backing memory.
/// Returns `None` when `buf` is not a direct buffer or its capacity exceeds `Int32`.
pub fn DirectBuffer::wrap(buf : JObject) -> DirectBuffer? {
  let addr = jni_direct_buffer_address(buf)
  if addr == 0UL {
    return None
  }
  let cap = jni_direct_buffer_capacity(buf)
  if cap < 0L || cap > 2147483647L {
    return None
  }
  Some({ obj: buf, addr, cap: cap.to_int(), })
}

///|
/// Allocates a `DirectBuffer` initialized with the contents of `src`.
pub fn DirectBuffer::from_bytes(src : Bytes) -> DirectBuffer? {
  match DirectBuffer::alloc(src.length()) {
    None => None
    Some(buf) => if buf.write_bytes(0, src) { Some(buf) } else { None }
  }
}

///|
/// Allocates a `DirectBuffer` initialized with `src` without copying to a temporary `Bytes`.
pub fn DirectBuffer::from_bytes_view(src : BytesView) -> DirectBuffer? {
  match DirectBuffer::alloc(src.length()) {
    None => None
    Some(buf) => if buf.write_bytes_view(0, src) { Some(buf) } else { None }
  }
}

///|
pub fn DirectBuffer::as_jobject(self : DirectBuffer) -> JObject {
  self.obj
}

///|
pub fn DirectBuffer::address(self : DirectBuffer) -> UInt64 {
  self.addr
}

///|
pub fn DirectBuffer::capacity(self : DirectBuffer) -> Int32 {
  self.cap
}

///|
/// Copies `len` bytes (default `src.length() - start`) from `src` into `self` at `offset`.
pub fn DirectBuffer::write_bytes(
  self : DirectBuffer,
  offset : Int32,
  src : Bytes,
  start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => src.length() - start
  }
  if offset < 0 ||
    start < 0 ||
    n < 0 ||
    n > src.length() - start ||
    n > self.cap - offset {
    return false
  }
  jni_direct_buffer_copy_bytes(self.obj, offset.to_int64(), src, start, n, 1) ==
  0
}

///|
/// Copies `src` directly from its backing `Bytes` slice into `self` at `offset`
/// without allocating an intermediate `Bytes`.
pub fn DirectBuffer::write_bytes_view(
  self : DirectBuffer,
  offset : Int32,
  src : BytesView,
) -> Bool {
  let n = src.length()
  if offset < 0 || n < 0 || n > self.cap - offset {
    return false
  }
  jni_direct_buffer_copy_bytes(
    self.obj,
    offset.to_int64(),
    src.data(),
    src.start_offset(),
    n,
    1,
  ) ==
  0
}

///|
/// Copies `len` bytes (default `dst.length() - start`) from `self` at `offset` into `dst`.
#deprecated("Mutating immutable Bytes is unsound; use DirectBuffer::read_into_bytes or DirectBuffer::to_bytes instead.")
pub fn DirectBuffer::read_bytes(
  self : DirectBuffer,
  offset : Int32,
  dst : Bytes,
  start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => dst.length() - start
  }
  if offset < 0 ||
    start < 0 ||
    n < 0 ||
    n > dst.length() - start ||
    n > self.cap - offset {
    return false
  }
  jni_direct_buffer_copy_bytes(self.obj, offset.to_int64(), dst, start, n, 0) ==
  0
}

///|
/// Copies `len` bytes (default `dst.length() - start`) from `self` at `offset` into mutable `dst`.
pub fn DirectBuffer::read_into_bytes(
  self : DirectBuffer,
  offset : Int32,
  dst : FixedArray[Byte],
  start~ : Int32 = 0,
  len? : Int32,
) -> Bool {
  let n = match len {
    Some(v) => v
    None => dst.length() - start
  }
  if offset < 0 ||
    start < 0 ||
    n < 0 ||
    n > dst.length() - start ||
    n > self.cap - offset {
    return false
  }
  jni_direct_buffer_copy_u8(self.obj, offset.to_int64(), dst, start, n, 0) == 0
}

///|
/// Copies `len` bytes (default remaining from `offset`) into a fresh `Bytes`.
pub fn DirectBuffer::to_bytes(
  self : DirectBuffer,
  offset~ : Int32 = 0,
  len? : Int32,
) -> Bytes? {
  let n = match len {
    Some(v) => v
    None => self.cap - offset
  }
  if offset < 0 || n < 0 || n > self.cap - offset {
    return None
  }
  let ok : FixedArray[Int32] = FixedArray::make(1, 0)
  let out = jni_direct_buffer_read_new(self.obj, offset.to_int64(), n, ok)
  if ok[0] != 0 {
    Some(out)
  } else {
    None
  }
}

///|
/// Returns the Java `ByteBuffer.position()` cursor.
pub fn DirectBuffer::position(self : DirectBuffer) -> Int32 {
  direct_buffer_position(self.obj)
}

///|
/// Returns the Java `ByteBuffer.limit()` cursor.
pub fn DirectBuffer::limit(self : DirectBuffer) -> Int32 {
  direct_buffer_limit(self.obj)
}

///|
/// Sets both `limit` and `position` on the underlying Java `ByteBuffer`.
/// Returns `false` if the range is out of `[0, capacity]` or on host.
pub fn DirectBuffer::set_position_limit(
  self : DirectBuffer,
  position : Int32,
  limit : Int32,
) -> Bool {
  if position < 0 || limit < position || limit > self.cap {
    return false
  }
  direct_buffer_set_position_limit(self.obj, position, limit)
}

///|
/// Copies the active Java buffer window `[position .. limit)` into a fresh `Bytes`.
pub fn DirectBuffer::remaining_bytes(self : DirectBuffer) -> Bytes? {
  let pos = self.position()
  let lim = self.limit()
  if pos < 0 || lim < pos || lim > self.cap {
    return None
  }
  self.to_bytes(offset=pos, len=lim - pos)
}
