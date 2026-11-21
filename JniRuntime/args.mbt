///|
/// `jvalue` slots. Filled in MoonBit; C reads the array as `const jvalue *`.
pub struct Args {
  slots : FixedArray[Int64]
  n : Int
}

///|
#borrow(obj)
pub extern "C" fn jni_object_peer(obj : JObject) -> UInt64 = "jni_object_peer"

///|
let empty_args : Args = { slots: FixedArray::make(0, 0L), n: 0 }

///|
/// Zero arguments share one value. A positive count allocates.
pub fn Args::make(n : Int) -> Args {
  if n == 0 {
    empty_args
  } else {
    { slots: FixedArray::make(n, 0L), n }
  }
}

///|
pub fn Args::length(self : Args) -> Int {
  self.n
}

///|
pub fn Args::slots(self : Args) -> FixedArray[Int64] {
  self.slots
}

///|
pub fn Args::set_i32(self : Args, index : Int, value : Int) -> Unit {
  self.slots[index] = value.to_int64()
}

///|
pub fn Args::get_i32(self : Args, index : Int) -> Int {
  self.slots[index].to_int()
}

///|
pub fn Args::set_i64(self : Args, index : Int, value : Int64) -> Unit {
  self.slots[index] = value
}

///|
pub fn Args::get_i64(self : Args, index : Int) -> Int64 {
  self.slots[index]
}

///|
pub fn Args::set_f32(self : Args, index : Int, value : Float) -> Unit {
  self.slots[index] = value.reinterpret_as_uint().to_int64()
}

///|
pub fn Args::get_f32(self : Args, index : Int) -> Float {
  Float::reinterpret_from_uint(self.slots[index].reinterpret_as_uint64().to_uint())
}

///|
pub fn Args::set_f64(self : Args, index : Int, value : Double) -> Unit {
  self.slots[index] = value.reinterpret_as_int64()
}

///|
pub fn Args::get_f64(self : Args, index : Int) -> Double {
  self.slots[index].reinterpret_as_double()
}

///|
pub fn Args::set_bool(self : Args, index : Int, value : Bool) -> Unit {
  self.slots[index] = if value { 1L } else { 0L }
}

///|
pub fn Args::set_i16(self : Args, index : Int, value : Int16) -> Unit {
  self.slots[index] = value.to_int64()
}

///|
pub fn Args::set_u16(self : Args, index : Int, value : UInt16) -> Unit {
  self.slots[index] = value.to_uint64().reinterpret_as_int64()
}

///|
pub fn Args::set_byte(self : Args, index : Int, value : Byte) -> Unit {
  self.slots[index] = value.to_int().to_int64()
}

///|
pub fn Args::set_obj(self : Args, index : Int, value : JObject) -> Unit {
  self.slots[index] = jni_object_peer(value).reinterpret_as_int64()
}

///|
/// A use the optimizer cannot delete. `ignore` inlines away, and Perceus then
/// drops a temporary `JObject` before `Call*MethodA` reads its global ref.
#borrow(obj)
extern "C" fn jni_keepalive(obj : JObject) -> Unit = "jni_keepalive"

///|
pub fn keepalive(obj : JObject) -> Unit {
  jni_keepalive(obj)
}
