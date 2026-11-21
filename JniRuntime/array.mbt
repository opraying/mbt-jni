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
#borrow(array_obj)
extern "C" fn jni_array_length(array_obj : JObject) -> Int = "jni_array_length"

///|
/// Length of any Java primitive or object array (`GetArrayLength`).
pub fn array_length(array_obj : JObject) -> Int {
  jni_array_length(array_obj)
}

///|
extern "C" fn jni_new_prim_array(kind : Int, len : Int) -> NullableObject = "jni_new_prim_array"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : Bytes,
  len : Int,
  store : Int,
) -> Int = "jni_array_region_bytes"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i32(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[Int],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_i32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i64(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[Int64],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_i64"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_f32(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[Float],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_f32"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_f64(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[Double],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_f64"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_u16(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[UInt16],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_u16"

///|
#borrow(array_obj, buf)
extern "C" fn jni_array_region_i16(
  array_obj : JObject,
  kind : Int,
  start : Int,
  buf : FixedArray[Int16],
  len : Int,
  store : Int,
) -> Int = "jni_array_region_i16"

///|
#borrow(cls, init_obj)
extern "C" fn jni_new_object_array(
  cls : JObject,
  len : Int,
  init_obj : JObject,
) -> NullableObject = "jni_new_object_array"

///|
#borrow(array_obj)
extern "C" fn jni_object_array_get(array_obj : JObject, index : Int) -> NullableObject = "jni_object_array_get"

///|
#borrow(array_obj, value)
extern "C" fn jni_object_array_set(
  array_obj : JObject,
  index : Int,
  value : JObject,
) -> Unit = "jni_object_array_set"

///|
pub fn mono_ns() -> Int64 {
  jni_mono_ns()
}

///|
pub fn new_boolean_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(0, len))
}

///|
pub fn new_byte_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(1, len))
}

///|
pub fn new_char_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(2, len))
}

///|
pub fn new_short_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(3, len))
}

///|
pub fn new_int_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(4, len))
}

///|
pub fn new_long_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(5, len))
}

///|
pub fn new_float_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(6, len))
}

///|
pub fn new_double_array(len : Int) -> JObject? {
  adopt_object(jni_new_prim_array(7, len))
}

///|
pub fn boolean_array_get(array_obj : JObject, start : Int, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 0, start, buf, buf.length(), 0))
}

///|
pub fn boolean_array_set(array_obj : JObject, start : Int, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 0, start, buf, buf.length(), 1))
}

///|
pub fn byte_array_get(array_obj : JObject, start : Int, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 1, start, buf, buf.length(), 0))
}

///|
pub fn byte_array_set(array_obj : JObject, start : Int, buf : Bytes) -> Unit {
  ignore(jni_array_region(array_obj, 1, start, buf, buf.length(), 1))
}

///|
pub fn char_array_get(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[UInt16],
) -> Unit {
  ignore(jni_array_region_u16(array_obj, 2, start, buf, buf.length(), 0))
}

///|
pub fn char_array_set(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[UInt16],
) -> Unit {
  ignore(jni_array_region_u16(array_obj, 2, start, buf, buf.length(), 1))
}

///|
pub fn short_array_get(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Int16],
) -> Unit {
  ignore(jni_array_region_i16(array_obj, 3, start, buf, buf.length(), 0))
}

///|
pub fn short_array_set(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Int16],
) -> Unit {
  ignore(jni_array_region_i16(array_obj, 3, start, buf, buf.length(), 1))
}

///|
pub fn int_array_get(array_obj : JObject, start : Int, buf : FixedArray[Int]) -> Unit {
  ignore(jni_array_region_i32(array_obj, 4, start, buf, buf.length(), 0))
}

///|
pub fn int_array_set(array_obj : JObject, start : Int, buf : FixedArray[Int]) -> Unit {
  ignore(jni_array_region_i32(array_obj, 4, start, buf, buf.length(), 1))
}

///|
pub fn long_array_get(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Int64],
) -> Unit {
  ignore(jni_array_region_i64(array_obj, 5, start, buf, buf.length(), 0))
}

///|
pub fn long_array_set(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Int64],
) -> Unit {
  ignore(jni_array_region_i64(array_obj, 5, start, buf, buf.length(), 1))
}

///|
pub fn float_array_get(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Float],
) -> Unit {
  ignore(jni_array_region_f32(array_obj, 6, start, buf, buf.length(), 0))
}

///|
pub fn float_array_set(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Float],
) -> Unit {
  ignore(jni_array_region_f32(array_obj, 6, start, buf, buf.length(), 1))
}

///|
pub fn double_array_get(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Double],
) -> Unit {
  ignore(jni_array_region_f64(array_obj, 7, start, buf, buf.length(), 0))
}

///|
pub fn double_array_set(
  array_obj : JObject,
  start : Int,
  buf : FixedArray[Double],
) -> Unit {
  ignore(jni_array_region_f64(array_obj, 7, start, buf, buf.length(), 1))
}

///|
pub fn new_object_array(cls : JObject, len : Int, init : JObject?) -> JObject? {
  let init_obj = match init {
    Some(obj) => obj
    None => jni_null_object()
  }
  let made = jni_new_object_array(cls, len, init_obj)
  let _hold = init_obj
  ignore(_hold)
  adopt_object(made)
}

///|
pub fn object_array_get(array_obj : JObject, index : Int) -> JObject? {
  adopt_object(jni_object_array_get(array_obj, index))
}

///|
pub fn object_array_set(array_obj : JObject, index : Int, value : JObject?) -> Unit {
  match value {
    Some(obj) => {
      jni_object_array_set(array_obj, index, obj)
      let _hold = obj
      ignore(_hold)
    }
    None => jni_object_array_set(array_obj, index, jni_null_object())
  }
}
