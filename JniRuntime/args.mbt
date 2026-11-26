///|
/// `jvalue` slots. Filled in MoonBit; C reads the array as `const jvalue *`.
pub struct Args {
  slots : FixedArray[Int64]
  n : Int32
  /// Bit i: slot i holds a local ref from `set_string` (see `drop_locals`).
  mut locals : Int32
}

///|
#borrow(obj)
pub extern "C" fn jni_object_peer(obj : JObject) -> UInt64 = "jni_object_peer"

///|
let empty_args : Args = { slots: FixedArray::make(0, 0L), n: 0, locals: 0, }

///|
/// Zero arguments share one value. A positive count allocates.
pub fn Args::make(n : Int32) -> Args {
  if n == 0 {
    empty_args
  } else {
    { slots: FixedArray::make(n, 0L), n, locals: 0, }
  }
}

///|
/// Number of slots.
pub fn Args::length(self : Args) -> Int32 {
  self.n
}

///|
/// The raw `jvalue` slots that C reads as `const jvalue *`.
pub fn Args::slots(self : Args) -> FixedArray[Int64] {
  self.slots
}

///|
/// Writes `value` into slot `index` as a JNI `int`.
pub fn Args::set_i32(self : Args, index : Int32, value : Int32) -> Unit {
  self.slots[index] = value.to_int64()
}

///|
/// Reads slot `index` as a JNI `int`.
pub fn Args::get_i32(self : Args, index : Int32) -> Int32 {
  self.slots[index].to_int()
}

///|
/// Writes `value` into slot `index` as a JNI `long`.
pub fn Args::set_i64(self : Args, index : Int32, value : Int64) -> Unit {
  self.slots[index] = value
}

///|
/// Reads slot `index` as a JNI `long`.
pub fn Args::get_i64(self : Args, index : Int32) -> Int64 {
  self.slots[index]
}

///|
/// Writes `value` into slot `index` as a JNI `float`.
pub fn Args::set_f32(self : Args, index : Int32, value : Float) -> Unit {
  self.slots[index] = value.reinterpret_as_uint().to_int64()
}

///|
/// Reads slot `index` as a JNI `float`.
pub fn Args::get_f32(self : Args, index : Int32) -> Float {
  Float::reinterpret_from_uint(
    self.slots[index].reinterpret_as_uint64().to_uint(),
  )
}

///|
/// Writes `value` into slot `index` as a JNI `double`.
pub fn Args::set_f64(self : Args, index : Int32, value : Double) -> Unit {
  self.slots[index] = value.reinterpret_as_int64()
}

///|
/// Reads slot `index` as a JNI `double`.
pub fn Args::get_f64(self : Args, index : Int32) -> Double {
  self.slots[index].reinterpret_as_double()
}

///|
/// Writes `value` into slot `index` as a JNI `boolean`.
pub fn Args::set_bool(self : Args, index : Int32, value : Bool) -> Unit {
  self.slots[index] = if value { 1L } else { 0L }
}

///|
/// Writes `value` into slot `index` as a JNI `short`.
pub fn Args::set_i16(self : Args, index : Int32, value : Int16) -> Unit {
  self.slots[index] = value.to_int64()
}

///|
/// Writes `value` into slot `index` as a JNI `char`.
pub fn Args::set_u16(self : Args, index : Int32, value : UInt16) -> Unit {
  self.slots[index] = value.to_uint64().reinterpret_as_int64()
}

///|
/// Writes `value` into slot `index` as a JNI `byte`.
pub fn Args::set_byte(self : Args, index : Int32, value : Byte) -> Unit {
  self.slots[index] = value.to_int().to_int64()
}

///|
/// Writes `value` into slot `index` as a JNI `Object`.
pub fn Args::set_obj(self : Args, index : Int32, value : JObject) -> Unit {
  self.slots[index] = jni_object_peer(value).reinterpret_as_int64()
}

///|
/// A use the optimizer cannot delete. `ignore` inlines away, and Perceus then
/// drops a temporary `JObject` before `Call*MethodA` reads its global ref.
#borrow(obj)
extern "C" fn jni_keepalive(obj : JObject) -> Unit = "jni_keepalive"

///|
/// Keeps `obj` alive up to this call. Generated code calls it after every
/// invoke that passes objects through `Args` (TRANSLATOR.md, "keepalive RC safety").
pub fn keepalive(obj : JObject) -> Unit {
  jni_keepalive(obj)
}

///|
#borrow(value)
extern "C" fn jni_string_local(value : String) -> UInt64 = "jni_string_local"

///|
extern "C" fn jni_delete_local(bits : UInt64) -> Unit = "jni_delete_local"

///|
/// Writes `value` into slot `index` as a new local `java.lang.String`.
/// Unlike `jstring`, no global ref and no GC-tracked `JObject` is made:
/// call `drop_locals` right after the call that reads the slot. Generated
/// bindings do this for every `String` parameter (BUILD.md "Runtime overhead").
pub fn Args::set_string(self : Args, index : Int32, value : String) -> Unit {
  let bits = jni_string_local(value)
  self.slots[index] = bits.reinterpret_as_int64()
  if bits != 0UL {
    self.locals = self.locals | (1 << index)
  }
}

///|
/// `set_string`, or a Java `null` for `None`.
pub fn Args::set_string_opt(
  self : Args,
  index : Int32,
  value : String?,
) -> Unit {
  match value {
    None => self.slots[index] = 0L
    Some(text) => self.set_string(index, text)
  }
}

///|
/// Deletes the local refs `set_string` put in the slots. Safe to call twice.
pub fn Args::drop_locals(self : Args) -> Unit {
  let mask = self.locals
  if mask == 0 {
    return
  }
  self.locals = 0
  let mut i = 0
  while i < self.n {
    if ((mask >> i) & 1) != 0 {
      jni_delete_local(self.slots[i].reinterpret_as_uint64())
      self.slots[i] = 0L
    }
    i = i + 1
  }
}
