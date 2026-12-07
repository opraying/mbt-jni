///|
/// Typed views of Java arrays. Each value is one JNI global ref; equality and
/// hashing are by identity (`IsSameObject`), like `JObject`.
///
/// Element access copies through JNI regions: `arr[i]` / `arr[i] = v` copy
/// one element, `to_array()` / `to_bytes()` / `iter()` copy the whole array
/// once. Prefer the bulk forms in loops. The untyped region functions in
/// `array.mbt` copy sub-ranges.

///|
fn check_index(index : Int32, length : Int32) -> Unit {
  if index < 0 || index >= length {
    abort(
      "Java array index out of bounds: index " +
      index.to_string() +
      ", length " +
      length.to_string(),
    )
  }
}

///|
/// Java `boolean[]`.
pub struct JBooleanArray(JObject)

///|
/// Wrap a Java `boolean[]` ref. Does not check the runtime type.
pub fn JBooleanArray::from_jobject(obj : JObject) -> JBooleanArray {
  JBooleanArray(obj)
}

///|
/// The underlying array ref.
pub fn JBooleanArray::as_jobject(self : JBooleanArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `boolean[length]`. `None` if allocation failed.
pub fn JBooleanArray::make(length : Int32) -> JBooleanArray? {
  match new_boolean_array(length) {
    None => None
    Some(obj) => Some(JBooleanArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JBooleanArray::length(self : JBooleanArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JBooleanArray::is_empty(self : JBooleanArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JBooleanArray::get(self : JBooleanArray, index : Int32) -> Bool {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_bool(self.0, index) != 0
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JBooleanArray::set(
  self : JBooleanArray,
  index : Int32,
  value : Bool,
) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_bool(self.0, index, if value { 1 } else { 0 })
}

///|
/// Copies up to `len` booleans (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of
/// elements copied, clamping to both array bounds.
pub fn JBooleanArray::read_into(
  self : JBooleanArray,
  src_offset : Int32,
  dst : FixedArray[Bool],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  let arr_len = self.length()
  if src_offset >= arr_len {
    return 0
  }
  let arr_avail = arr_len - src_offset
  let n = if max_n < arr_avail { max_n } else { arr_avail }
  if n <= 0 {
    return 0
  }
  let raw : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  let copied = jni_array_region_slice_u8(self.0, 0, src_offset, raw, 0, n, 0)
  for i in 0..<copied {
    dst[dst_offset + i] = raw[i] != b'\x00'
  }
  copied
}

///|
/// Copies up to `len` booleans (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the
/// number of elements written, clamping to both array bounds.
pub fn JBooleanArray::write_from(
  self : JBooleanArray,
  dst_offset : Int32,
  src : FixedArray[Bool],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  let arr_len = self.length()
  if dst_offset >= arr_len {
    return 0
  }
  let arr_avail = arr_len - dst_offset
  let n = if max_n < arr_avail { max_n } else { arr_avail }
  if n <= 0 {
    return 0
  }
  let raw = Bytes::makei(n, i => {
    if src[src_offset + i] {
      b'\x01'
    } else {
      b'\x00'
    }
  })
  jni_array_region_slice_bytes(self.0, 0, dst_offset, raw, 0, n, 1)
}

///|
/// Copy this Java `boolean[]` into a MoonBit `FixedArray[Bool]`.
pub fn JBooleanArray::to_array(self : JBooleanArray) -> FixedArray[Bool] {
  let n = self.length()
  let raw : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  if n > 0 {
    boolean_array_get_into(self.0, 0, raw)
  }
  FixedArray::makei(n, i => raw[i] != b'\x00')
}

///|
/// Allocate a Java `boolean[]` holding `values`. `None` if allocation failed.
pub fn JBooleanArray::from_array(values : FixedArray[Bool]) -> JBooleanArray? {
  match new_boolean_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        let raw = Bytes::makei(values.length(), i => {
          if values[i] {
            b'\x01'
          } else {
            b'\x00'
          }
        })
        boolean_array_set(obj, 0, raw)
      }
      Some(JBooleanArray(obj))
    }
  }
}

///|
/// Allocate a Java `boolean[]` holding `values`, raising `JniError` on JVM failure.
pub fn JBooleanArray::of(
  values : ArrayView[Bool],
) -> JBooleanArray raise JniError {
  let fixed = FixedArray::makei(values.length(), fn(i) { values[i] })
  match JBooleanArray::from_array(fixed) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JBooleanArray::iter(self : JBooleanArray) -> Iter[Bool] {
  self.to_array().iter()
}

///|
pub impl Eq for JBooleanArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JBooleanArray with Eq::{equal, not_equal}

///|
pub impl Hash for JBooleanArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JBooleanArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JBooleanArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JBooleanArray with Show::{output, to_string}

///|
/// `<JBooleanArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JBooleanArray with fn to_repr(self) {
  Repr::opaque_("JBooleanArray", Repr(self.to_array()))
}

///|
pub extend JBooleanArray with Debug::{to_repr}

///|
/// Java `byte[]`.
pub struct JByteArray(JObject)

///|
/// Wrap a Java `byte[]` ref. Does not check the runtime type.
pub fn JByteArray::from_jobject(obj : JObject) -> JByteArray {
  JByteArray(obj)
}

///|
/// The underlying array ref.
pub fn JByteArray::as_jobject(self : JByteArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `byte[length]`. `None` if allocation failed.
pub fn JByteArray::make(length : Int32) -> JByteArray? {
  match new_byte_array(length) {
    None => None
    Some(obj) => Some(JByteArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JByteArray::length(self : JByteArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JByteArray::is_empty(self : JByteArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JByteArray::get(self : JByteArray, index : Int32) -> Byte {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_byte_array_get_one(self.0, index).to_byte()
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JByteArray::set(self : JByteArray, index : Int32, value : Byte) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_byte_array_set_one(self.0, index, value.to_int())
}

///|
/// Copies up to `len` bytes (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` directly into `dst[dst_offset..]` without intermediate
/// allocation. Returns the number of bytes copied, clamping to both array bounds.
pub fn JByteArray::read_into_bytes(
  self : JByteArray,
  src_offset : Int32,
  dst : FixedArray[Byte],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_u8(self.0, 1, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies bytes from `src` directly into `self` starting at `dst_offset` without
/// intermediate allocation. Returns the number of bytes written, clamping to `self`'s bounds.
pub fn JByteArray::write_from_view(
  self : JByteArray,
  dst_offset : Int32,
  src : BytesView,
) -> Int32 {
  if dst_offset < 0 || src.length() <= 0 {
    return 0
  }
  jni_array_region_slice_bytes(
    self.0,
    1,
    dst_offset,
    src.data(),
    src.start_offset(),
    src.length(),
    1,
  )
}

///|
/// Zero-copy critical blit from `self[src_offset .. src_offset + len)` into
/// `dst[dst_offset .. dst_offset + len)` using `GetPrimitiveArrayCritical` + `memcpy`.
/// Returns `false` if any offset or length is out of bounds or on host.
pub fn JByteArray::blit_to_direct_buffer(
  self : JByteArray,
  src_offset : Int32,
  dst : DirectBuffer,
  dst_offset : Int32,
  len : Int32,
) -> Bool {
  if src_offset < 0 ||
    dst_offset < 0 ||
    len < 0 ||
    dst_offset > dst.cap ||
    len > dst.cap - dst_offset {
    return false
  }
  jni_prim_array_blit_direct_buffer(
    self.0,
    1,
    src_offset,
    dst.obj,
    dst_offset,
    len,
    1,
  ) !=
  0
}

///|
/// Zero-copy critical blit from `src[src_offset .. src_offset + len)` into
/// `self[dst_offset .. dst_offset + len)` using `GetPrimitiveArrayCritical` + `memcpy`.
/// Returns `false` if any offset or length is out of bounds or on host.
pub fn JByteArray::blit_from_direct_buffer(
  self : JByteArray,
  dst_offset : Int32,
  src : DirectBuffer,
  src_offset : Int32,
  len : Int32,
) -> Bool {
  if dst_offset < 0 ||
    src_offset < 0 ||
    len < 0 ||
    src_offset > src.cap ||
    len > src.cap - src_offset {
    return false
  }
  jni_prim_array_blit_direct_buffer(
    self.0,
    1,
    dst_offset,
    src.obj,
    src_offset,
    len,
    0,
  ) !=
  0
}

///|
/// Copy this Java `byte[]` into MoonBit `Bytes` (one region copy).
pub fn JByteArray::to_bytes(self : JByteArray) -> Bytes {
  let n = self.length()
  if n <= 0 {
    b""
  } else {
    jni_byte_array_read_new(self.0, 0, n)
  }
}

///|
/// Copies the `[start, end)` byte sub-range into MoonBit `Bytes` (`GetByteArrayRegion`),
/// clamping out-of-range offsets to `[0, length]`. Also available as `arr[start:end]`.
#alias("_[_:_]")
pub fn JByteArray::clamped_view(
  self : JByteArray,
  start~ : Int32 = 0,
  end? : Int32,
) -> Bytes {
  let len = self.length()
  let lo = if start < 0 { 0 } else if start > len { len } else { start }
  let raw_hi = match end {
    None => len
    Some(e) => if e < 0 { 0 } else if e > len { len } else { e }
  }
  let hi = if raw_hi > lo { raw_hi } else { lo }
  let n = hi - lo
  if n <= 0 {
    b""
  } else {
    jni_byte_array_read_new(self.0, lo, n)
  }
}

///|
/// Allocate a Java `byte[]` holding `bytes`. `None` if allocation failed.
pub fn JByteArray::from_bytes(bytes : Bytes) -> JByteArray? {
  match new_byte_array(bytes.length()) {
    None => None
    Some(obj) => {
      if bytes.length() > 0 {
        byte_array_set(obj, 0, bytes)
      }
      Some(JByteArray(obj))
    }
  }
}

///|
/// Allocate a Java `byte[]` directly from `view` without copying to a temporary `Bytes`.
pub fn JByteArray::from_bytes_view(view : BytesView) -> JByteArray? {
  match new_byte_array(view.length()) {
    None => None
    Some(obj) => {
      if view.length() > 0 {
        byte_array_set_view(obj, 0, view)
      }
      Some(JByteArray(obj))
    }
  }
}

///|
/// Allocate a Java `byte[]` holding `view`, raising `JniError` on JVM failure.
pub fn JByteArray::of_bytes(view : BytesView) -> JByteArray raise JniError {
  match JByteArray::from_bytes_view(view) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Copy this Java `byte[]` into MoonBit `Bytes` and check pending JNI exceptions.
pub fn JByteArray::to_bytes_checked(self : JByteArray) -> Bytes raise JniError {
  let out = self.to_bytes()
  check_jni()
  out
}

///|
/// Copy this Java `byte[]` into a MoonBit `FixedArray[Byte]`.
pub fn JByteArray::to_array(self : JByteArray) -> FixedArray[Byte] {
  let raw = self.to_bytes()
  FixedArray::makei(raw.length(), i => raw[i])
}

///|
/// Allocate a Java `byte[]` holding `values`. `None` if allocation failed.
pub fn JByteArray::from_array(values : FixedArray[Byte]) -> JByteArray? {
  JByteArray::from_bytes(Bytes::makei(values.length(), i => values[i]))
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JByteArray::iter(self : JByteArray) -> Iter[Byte] {
  let raw = self.to_bytes()
  raw.iter()
}

///|
pub impl Eq for JByteArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JByteArray with Eq::{equal, not_equal}

///|
pub impl Hash for JByteArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JByteArray with Hash::{hash_combine, hash}

///|
/// Prints the elements as unsigned values, for example `[1, 2, 255]`.
pub impl Show for JByteArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_int().to_string())
  }
  logger.write_string("]")
}

///|
pub extend JByteArray with Show::{output, to_string}

///|
/// `<JByteArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JByteArray with fn to_repr(self) {
  Repr::opaque_("JByteArray", Repr(self.to_array()))
}

///|
pub extend JByteArray with Debug::{to_repr}

///|
/// Java `char[]`.
pub struct JCharArray(JObject)

///|
/// Wrap a Java `char[]` ref. Does not check the runtime type.
pub fn JCharArray::from_jobject(obj : JObject) -> JCharArray {
  JCharArray(obj)
}

///|
/// The underlying array ref.
pub fn JCharArray::as_jobject(self : JCharArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `char[length]`. `None` if allocation failed.
pub fn JCharArray::make(length : Int32) -> JCharArray? {
  match new_char_array(length) {
    None => None
    Some(obj) => Some(JCharArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JCharArray::length(self : JCharArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JCharArray::is_empty(self : JCharArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JCharArray::get(self : JCharArray, index : Int32) -> UInt16 {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_char(self.0, index).to_uint16()
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JCharArray::set(
  self : JCharArray,
  index : Int32,
  value : UInt16,
) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_char(self.0, index, value.to_int())
}

///|
/// Copies up to `len` UTF-16 code units (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JCharArray::read_into(
  self : JCharArray,
  src_offset : Int32,
  dst : FixedArray[UInt16],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_u16(self.0, 2, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` UTF-16 code units (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JCharArray::write_from(
  self : JCharArray,
  dst_offset : Int32,
  src : FixedArray[UInt16],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_u16(self.0, 2, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Copy this Java `char[]` into a MoonBit `FixedArray[UInt16]` (one region copy).
pub fn JCharArray::to_array(self : JCharArray) -> FixedArray[UInt16] {
  let n = self.length()
  let out : FixedArray[UInt16] = FixedArray::make(n, 0)
  if n > 0 {
    char_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `char[]` holding `values`. `None` if allocation failed.
pub fn JCharArray::from_array(values : FixedArray[UInt16]) -> JCharArray? {
  match new_char_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        char_array_set(obj, 0, values)
      }
      Some(JCharArray(obj))
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JCharArray::iter(self : JCharArray) -> Iter[UInt16] {
  self.to_array().iter()
}

///|
pub impl Eq for JCharArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JCharArray with Eq::{equal, not_equal}

///|
pub impl Hash for JCharArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JCharArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JCharArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JCharArray with Show::{output, to_string}

///|
/// `<JCharArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JCharArray with fn to_repr(self) {
  Repr::opaque_("JCharArray", Repr(self.to_array()))
}

///|
pub extend JCharArray with Debug::{to_repr}

///|
/// Java `short[]`.
pub struct JShortArray(JObject)

///|
/// Wrap a Java `short[]` ref. Does not check the runtime type.
pub fn JShortArray::from_jobject(obj : JObject) -> JShortArray {
  JShortArray(obj)
}

///|
/// The underlying array ref.
pub fn JShortArray::as_jobject(self : JShortArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `short[length]`. `None` if allocation failed.
pub fn JShortArray::make(length : Int32) -> JShortArray? {
  match new_short_array(length) {
    None => None
    Some(obj) => Some(JShortArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JShortArray::length(self : JShortArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JShortArray::is_empty(self : JShortArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JShortArray::get(self : JShortArray, index : Int32) -> Int16 {
  if index < 0 {
    check_index(index, self.length())
  }
  Int16::from_int(jni_prim_array_get_one_short(self.0, index))
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JShortArray::set(
  self : JShortArray,
  index : Int32,
  value : Int16,
) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_short(self.0, index, value.to_int())
}

///|
/// Copies up to `len` shorts (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JShortArray::read_into(
  self : JShortArray,
  src_offset : Int32,
  dst : FixedArray[Int16],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_i16(self.0, 3, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` shorts (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JShortArray::write_from(
  self : JShortArray,
  dst_offset : Int32,
  src : FixedArray[Int16],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_i16(self.0, 3, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Copy this Java `short[]` into a MoonBit `FixedArray[Int16]` (one region copy).
pub fn JShortArray::to_array(self : JShortArray) -> FixedArray[Int16] {
  let n = self.length()
  let out : FixedArray[Int16] = FixedArray::make(n, 0)
  if n > 0 {
    short_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `short[]` holding `values`. `None` if allocation failed.
pub fn JShortArray::from_array(values : FixedArray[Int16]) -> JShortArray? {
  match new_short_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        short_array_set(obj, 0, values)
      }
      Some(JShortArray(obj))
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JShortArray::iter(self : JShortArray) -> Iter[Int16] {
  self.to_array().iter()
}

///|
pub impl Eq for JShortArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JShortArray with Eq::{equal, not_equal}

///|
pub impl Hash for JShortArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JShortArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JShortArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JShortArray with Show::{output, to_string}

///|
/// `<JShortArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JShortArray with fn to_repr(self) {
  Repr::opaque_("JShortArray", Repr(self.to_array()))
}

///|
pub extend JShortArray with Debug::{to_repr}

///|
/// Java `int[]`.
pub struct JIntArray(JObject)

///|
/// Wrap a Java `int[]` ref. Does not check the runtime type.
pub fn JIntArray::from_jobject(obj : JObject) -> JIntArray {
  JIntArray(obj)
}

///|
/// The underlying array ref.
pub fn JIntArray::as_jobject(self : JIntArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `int[length]`. `None` if allocation failed.
pub fn JIntArray::make(length : Int32) -> JIntArray? {
  match new_int_array(length) {
    None => None
    Some(obj) => Some(JIntArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JIntArray::length(self : JIntArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JIntArray::is_empty(self : JIntArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JIntArray::get(self : JIntArray, index : Int32) -> Int32 {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_int(self.0, index)
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JIntArray::set(self : JIntArray, index : Int32, value : Int32) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_int(self.0, index, value)
}

///|
/// Copies up to `len` ints (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JIntArray::read_into(
  self : JIntArray,
  src_offset : Int32,
  dst : FixedArray[Int32],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_i32(self.0, 4, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` ints (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JIntArray::write_from(
  self : JIntArray,
  dst_offset : Int32,
  src : FixedArray[Int32],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_i32(self.0, 4, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Copy this Java `int[]` into a MoonBit `FixedArray[Int]` (one region copy).
pub fn JIntArray::to_array(self : JIntArray) -> FixedArray[Int32] {
  let n = self.length()
  let out : FixedArray[Int32] = FixedArray::make(n, 0)
  if n > 0 {
    int_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `int[]` holding `values`. `None` if allocation failed.
pub fn JIntArray::from_array(values : FixedArray[Int32]) -> JIntArray? {
  match new_int_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        int_array_set(obj, 0, values)
      }
      Some(JIntArray(obj))
    }
  }
}

///|
/// Allocate a Java `int[]` holding `values`, raising `JniError` on JVM failure.
pub fn JIntArray::of(values : ArrayView[Int32]) -> JIntArray raise JniError {
  let fixed = FixedArray::makei(values.length(), fn(i) { values[i] })
  match JIntArray::from_array(fixed) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JIntArray::iter(self : JIntArray) -> Iter[Int32] {
  self.to_array().iter()
}

///|
pub impl Eq for JIntArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JIntArray with Eq::{equal, not_equal}

///|
pub impl Hash for JIntArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JIntArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JIntArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JIntArray with Show::{output, to_string}

///|
/// `<JIntArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JIntArray with fn to_repr(self) {
  Repr::opaque_("JIntArray", Repr(self.to_array()))
}

///|
pub extend JIntArray with Debug::{to_repr}

///|
/// Java `long[]`.
pub struct JLongArray(JObject)

///|
/// Wrap a Java `long[]` ref. Does not check the runtime type.
pub fn JLongArray::from_jobject(obj : JObject) -> JLongArray {
  JLongArray(obj)
}

///|
/// The underlying array ref.
pub fn JLongArray::as_jobject(self : JLongArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `long[length]`. `None` if allocation failed.
pub fn JLongArray::make(length : Int32) -> JLongArray? {
  match new_long_array(length) {
    None => None
    Some(obj) => Some(JLongArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JLongArray::length(self : JLongArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JLongArray::is_empty(self : JLongArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JLongArray::get(self : JLongArray, index : Int32) -> Int64 {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_long(self.0, index)
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JLongArray::set(self : JLongArray, index : Int32, value : Int64) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_long(self.0, index, value)
}

///|
/// Copies up to `len` longs (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JLongArray::read_into(
  self : JLongArray,
  src_offset : Int32,
  dst : FixedArray[Int64],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_i64(self.0, 5, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` longs (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JLongArray::write_from(
  self : JLongArray,
  dst_offset : Int32,
  src : FixedArray[Int64],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_i64(self.0, 5, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Copy this Java `long[]` into a MoonBit `FixedArray[Int64]` (one region copy).
pub fn JLongArray::to_array(self : JLongArray) -> FixedArray[Int64] {
  let n = self.length()
  let out : FixedArray[Int64] = FixedArray::make(n, 0)
  if n > 0 {
    long_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `long[]` holding `values`. `None` if allocation failed.
pub fn JLongArray::from_array(values : FixedArray[Int64]) -> JLongArray? {
  match new_long_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        long_array_set(obj, 0, values)
      }
      Some(JLongArray(obj))
    }
  }
}

///|
/// Allocate a Java `long[]` holding `values`, raising `JniError` on JVM failure.
pub fn JLongArray::of(values : ArrayView[Int64]) -> JLongArray raise JniError {
  let fixed = FixedArray::makei(values.length(), fn(i) { values[i] })
  match JLongArray::from_array(fixed) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JLongArray::iter(self : JLongArray) -> Iter[Int64] {
  self.to_array().iter()
}

///|
pub impl Eq for JLongArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JLongArray with Eq::{equal, not_equal}

///|
pub impl Hash for JLongArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JLongArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JLongArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JLongArray with Show::{output, to_string}

///|
/// `<JLongArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JLongArray with fn to_repr(self) {
  Repr::opaque_("JLongArray", Repr(self.to_array()))
}

///|
pub extend JLongArray with Debug::{to_repr}

///|
/// Java `float[]`.
pub struct JFloatArray(JObject)

///|
/// Wrap a Java `float[]` ref. Does not check the runtime type.
pub fn JFloatArray::from_jobject(obj : JObject) -> JFloatArray {
  JFloatArray(obj)
}

///|
/// The underlying array ref.
pub fn JFloatArray::as_jobject(self : JFloatArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `float[length]`. `None` if allocation failed.
pub fn JFloatArray::make(length : Int32) -> JFloatArray? {
  match new_float_array(length) {
    None => None
    Some(obj) => Some(JFloatArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JFloatArray::length(self : JFloatArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JFloatArray::is_empty(self : JFloatArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JFloatArray::get(self : JFloatArray, index : Int32) -> Float {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_float(self.0, index)
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JFloatArray::set(
  self : JFloatArray,
  index : Int32,
  value : Float,
) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_float(self.0, index, value)
}

///|
/// Copies up to `len` floats (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JFloatArray::read_into(
  self : JFloatArray,
  src_offset : Int32,
  dst : FixedArray[Float],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_f32(self.0, 6, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` floats (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JFloatArray::write_from(
  self : JFloatArray,
  dst_offset : Int32,
  src : FixedArray[Float],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_f32(self.0, 6, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Zero-copy critical blit of `elem_count` floats from `self[src_offset..]`
/// into `dst` starting at `dst_byte_offset` (`elem_count * 4` bytes) using
/// `GetPrimitiveArrayCritical` + `memcpy`.
/// Returns `false` if any offset or count is out of bounds or on host.
pub fn JFloatArray::blit_to_direct_buffer(
  self : JFloatArray,
  src_offset : Int32,
  dst : DirectBuffer,
  dst_byte_offset : Int32,
  elem_count : Int32,
) -> Bool {
  if src_offset < 0 ||
    dst_byte_offset < 0 ||
    elem_count < 0 ||
    dst_byte_offset > dst.cap {
    return false
  }
  let byte_len = elem_count.to_int64() * 4L
  if byte_len > (dst.cap - dst_byte_offset).to_int64() {
    return false
  }
  jni_prim_array_blit_direct_buffer(
    self.0,
    6,
    src_offset,
    dst.obj,
    dst_byte_offset,
    elem_count,
    1,
  ) !=
  0
}

///|
/// Zero-copy critical blit of `elem_count` floats from `src` starting at
/// `src_byte_offset` (`elem_count * 4` bytes) into `self[dst_offset..]` using
/// `GetPrimitiveArrayCritical` + `memcpy`.
/// Returns `false` if any offset or count is out of bounds or on host.
pub fn JFloatArray::blit_from_direct_buffer(
  self : JFloatArray,
  dst_offset : Int32,
  src : DirectBuffer,
  src_byte_offset : Int32,
  elem_count : Int32,
) -> Bool {
  if dst_offset < 0 ||
    src_byte_offset < 0 ||
    elem_count < 0 ||
    src_byte_offset > src.cap {
    return false
  }
  let byte_len = elem_count.to_int64() * 4L
  if byte_len > (src.cap - src_byte_offset).to_int64() {
    return false
  }
  jni_prim_array_blit_direct_buffer(
    self.0,
    6,
    dst_offset,
    src.obj,
    src_byte_offset,
    elem_count,
    0,
  ) !=
  0
}

///|
/// Copy this Java `float[]` into a MoonBit `FixedArray[Float]` (one region copy).
pub fn JFloatArray::to_array(self : JFloatArray) -> FixedArray[Float] {
  let n = self.length()
  let out : FixedArray[Float] = FixedArray::make(n, 0)
  if n > 0 {
    float_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `float[]` holding `values`. `None` if allocation failed.
pub fn JFloatArray::from_array(values : FixedArray[Float]) -> JFloatArray? {
  match new_float_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        float_array_set(obj, 0, values)
      }
      Some(JFloatArray(obj))
    }
  }
}

///|
/// Allocate a Java `float[]` holding `values`, raising `JniError` on JVM failure.
pub fn JFloatArray::of(values : ArrayView[Float]) -> JFloatArray raise JniError {
  let fixed = FixedArray::makei(values.length(), fn(i) { values[i] })
  match JFloatArray::from_array(fixed) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JFloatArray::iter(self : JFloatArray) -> Iter[Float] {
  self.to_array().iter()
}

///|
pub impl Eq for JFloatArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JFloatArray with Eq::{equal, not_equal}

///|
pub impl Hash for JFloatArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JFloatArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JFloatArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JFloatArray with Show::{output, to_string}

///|
/// `<JFloatArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JFloatArray with fn to_repr(self) {
  Repr::opaque_("JFloatArray", Repr(self.to_array()))
}

///|
pub extend JFloatArray with Debug::{to_repr}

///|
/// Java `double[]`.
pub struct JDoubleArray(JObject)

///|
/// Wrap a Java `double[]` ref. Does not check the runtime type.
pub fn JDoubleArray::from_jobject(obj : JObject) -> JDoubleArray {
  JDoubleArray(obj)
}

///|
/// The underlying array ref.
pub fn JDoubleArray::as_jobject(self : JDoubleArray) -> JObject {
  self.0
}

///|
/// Allocate a zero-filled Java `double[length]`. `None` if allocation failed.
pub fn JDoubleArray::make(length : Int32) -> JDoubleArray? {
  match new_double_array(length) {
    None => None
    Some(obj) => Some(JDoubleArray(obj))
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn JDoubleArray::length(self : JDoubleArray) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn JDoubleArray::is_empty(self : JDoubleArray) -> Bool {
  self.length() == 0
}

///|
/// Element `index`. Aborts when `index` is out of bounds.
#alias("_[_]")
pub fn JDoubleArray::get(self : JDoubleArray, index : Int32) -> Double {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_get_one_double(self.0, index)
}

///|
/// Store `value` at `index`. Aborts when `index` is out of bounds.
#alias("_[_]=_")
pub fn JDoubleArray::set(
  self : JDoubleArray,
  index : Int32,
  value : Double,
) -> Unit {
  if index < 0 {
    check_index(index, self.length())
  }
  jni_prim_array_set_one_double(self.0, index, value)
}

///|
/// Copies up to `len` doubles (default remaining in `dst` from `dst_offset`)
/// starting at `src_offset` into `dst[dst_offset..]`. Returns the number of elements copied.
pub fn JDoubleArray::read_into(
  self : JDoubleArray,
  src_offset : Int32,
  dst : FixedArray[Double],
  dst_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if src_offset < 0 || dst_offset < 0 || dst_offset >= dst.length() {
    return 0
  }
  let dst_avail = dst.length() - dst_offset
  let requested = match len {
    Some(v) => v
    None => dst_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < dst_avail { requested } else { dst_avail }
  jni_array_region_slice_f64(self.0, 7, src_offset, dst, dst_offset, max_n, 0)
}

///|
/// Copies up to `len` doubles (default remaining in `src` from `src_offset`)
/// from `src[src_offset..]` into `self` starting at `dst_offset`. Returns the number written.
pub fn JDoubleArray::write_from(
  self : JDoubleArray,
  dst_offset : Int32,
  src : FixedArray[Double],
  src_offset~ : Int32 = 0,
  len? : Int32,
) -> Int32 {
  if dst_offset < 0 || src_offset < 0 || src_offset >= src.length() {
    return 0
  }
  let src_avail = src.length() - src_offset
  let requested = match len {
    Some(v) => v
    None => src_avail
  }
  if requested <= 0 {
    return 0
  }
  let max_n = if requested < src_avail { requested } else { src_avail }
  jni_array_region_slice_f64(self.0, 7, dst_offset, src, src_offset, max_n, 1)
}

///|
/// Copy this Java `double[]` into a MoonBit `FixedArray[Double]` (one region copy).
pub fn JDoubleArray::to_array(self : JDoubleArray) -> FixedArray[Double] {
  let n = self.length()
  let out : FixedArray[Double] = FixedArray::make(n, 0)
  if n > 0 {
    double_array_get(self.0, 0, out)
  }
  out
}

///|
/// Allocate a Java `double[]` holding `values`. `None` if allocation failed.
pub fn JDoubleArray::from_array(values : FixedArray[Double]) -> JDoubleArray? {
  match new_double_array(values.length()) {
    None => None
    Some(obj) => {
      if values.length() > 0 {
        double_array_set(obj, 0, values)
      }
      Some(JDoubleArray(obj))
    }
  }
}

///|
/// Allocate a Java `double[]` holding `values`, raising `JniError` on JVM failure.
pub fn JDoubleArray::of(
  values : ArrayView[Double],
) -> JDoubleArray raise JniError {
  let fixed = FixedArray::makei(values.length(), fn(i) { values[i] })
  match JDoubleArray::from_array(fixed) {
    Some(arr) => arr
    None => {
      check_jni()
      raise Missing
    }
  }
}

///|
/// Iterate over a snapshot of the elements, taken with one region copy.
pub fn JDoubleArray::iter(self : JDoubleArray) -> Iter[Double] {
  self.to_array().iter()
}

///|
pub impl Eq for JDoubleArray with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JDoubleArray with Eq::{equal, not_equal}

///|
pub impl Hash for JDoubleArray with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JDoubleArray with Hash::{hash_combine, hash}

///|
/// Prints the elements, for example `[1, 2, 3]`.
pub impl Show for JDoubleArray with fn output(self, logger) {
  logger.write_string("[")
  for i, v in self.to_array() {
    if i > 0 {
      logger.write_string(", ")
    }
    logger.write_string(v.to_string())
  }
  logger.write_string("]")
}

///|
pub extend JDoubleArray with Show::{output, to_string}

///|
/// `<JDoubleArray: [...]>`, so `assert_eq` and `debug_inspect` show the elements.
pub impl Debug for JDoubleArray with fn to_repr(self) {
  Repr::opaque_("JDoubleArray", Repr(self.to_array()))
}

///|
pub extend JDoubleArray with Debug::{to_repr}

///|
/// Java `T[]`. `T` is the element wrapper (`TextView`, `JIntArray`, …);
/// reading an element calls `T::from_jobject`, no extra array is allocated.
pub struct JObjectArray[T](JObject)

///|
/// Wrap a Java object array ref. Does not check the runtime type.
pub fn[T] JObjectArray::from_jobject(obj : JObject) -> JObjectArray[T] {
  JObjectArray(obj)
}

///|
/// The underlying array ref.
pub fn[T] JObjectArray::as_jobject(self : JObjectArray[T]) -> JObject {
  self.0
}

///|
/// Allocate a Java `T[length]` of nulls. `T::static_class_name()` names the
/// element class; `None` if it is unknown, not found, or allocation failed.
pub fn[T : JavaObject] JObjectArray::make(length : Int32) -> JObjectArray[T]? {
  match T::static_class_name() {
    None => None
    Some(name) =>
      match find_class(name) {
        None => None
        Some(cls) =>
          match new_object_array(cls, length, None) {
            None => None
            Some(obj) => Some(JObjectArray(obj))
          }
      }
  }
}

///|
/// Number of elements (`GetArrayLength`).
pub fn[T] JObjectArray::length(self : JObjectArray[T]) -> Int32 {
  array_length(self.0)
}

///|
/// `true` when the array has no elements.
pub fn[T] JObjectArray::is_empty(self : JObjectArray[T]) -> Bool {
  self.length() == 0
}

///|
/// Element `index`; `None` for a Java `null` element. Aborts when `index`
/// is out of bounds.
#alias("_[_]")
pub fn[T : JavaObject] JObjectArray::get(
  self : JObjectArray[T],
  index : Int32,
) -> T? {
  check_index(index, self.length())
  match object_array_get(self.0, index) {
    None => None
    Some(obj) => Some(T::from_jobject(obj))
  }
}

///|
/// Store `value` (`None` stores `null`) at `index`. Aborts when `index` is
/// out of bounds; an element of the wrong runtime type leaves an
/// `ArrayStoreException` for the next `check_jni()`.
#alias("_[_]=_")
pub fn[T : JavaObject] JObjectArray::set(
  self : JObjectArray[T],
  index : Int32,
  value : T?,
) -> Unit {
  check_index(index, self.length())
  match value {
    None => object_array_set(self.0, index, None)
    Some(elem) => object_array_set(self.0, index, Some(elem.as_jobject()))
  }
}

///|
/// Iterate over the elements in index order (`None` for `null`). The length
/// is read once, when iteration starts.
pub fn[T : JavaObject] JObjectArray::iter(self : JObjectArray[T]) -> Iter[T?] {
  let n = self.length()
  let mut i = 0
  Iter(fn() {
    if i < n {
      let elem = match object_array_get(self.0, i) {
        None => None
        Some(obj) => Some(T::from_jobject(obj))
      }
      i = i + 1
      Some(elem)
    } else {
      None
    }
  })
}

///|
/// Copy the elements into a MoonBit `Array` (`None` for `null`).
pub fn[T : JavaObject] JObjectArray::to_array(
  self : JObjectArray[T],
) -> Array[T?] {
  self.iter().collect()
}

///|
/// Allocate a Java `T[]` holding `values`. See `JObjectArray::make`.
pub fn[T : JavaObject] JObjectArray::from_array(
  values : ArrayView[T?],
) -> JObjectArray[T]? {
  match JObjectArray::make(values.length()) {
    None => None
    Some(arr) => {
      for i, value in values {
        arr.set(i, value)
      }
      Some(arr)
    }
  }
}

///|
pub impl[T] Eq for JObjectArray[T] with fn equal(self, other) {
  self.0 == other.0
}

///|
pub extend JObjectArray with Eq::{equal, not_equal}

///|
pub impl[T] Hash for JObjectArray[T] with fn hash_combine(self, hasher) {
  self.0.hash_combine(hasher)
}

///|
pub extend JObjectArray with Hash::{hash_combine, hash}

///|
/// Prints each element's `toString()`, `null` for null, for example
/// `[a, null, b]`.
pub impl[T] Show for JObjectArray[T] with fn output(self, logger) {
  let n = self.length()
  logger.write_string("[")
  for i in 0..<n {
    if i > 0 {
      logger.write_string(", ")
    }
    match object_array_get(self.0, i) {
      None => logger.write_string("null")
      Some(obj) => logger.write_string(obj.to_string())
    }
  }
  logger.write_string("]")
}

///|
pub extend JObjectArray with Show::{output, to_string}
