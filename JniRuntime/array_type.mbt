///|
/// Typed views of Java arrays. The value is still one global ref.
/// Region copies stay on the untyped functions in `array.mbt`.
pub struct JBooleanArray {
  obj : JObject
}

///|
pub struct JByteArray {
  obj : JObject
}

///|
pub struct JCharArray {
  obj : JObject
}

///|
pub struct JShortArray {
  obj : JObject
}

///|
pub struct JIntArray {
  obj : JObject
}

///|
pub struct JLongArray {
  obj : JObject
}

///|
pub struct JFloatArray {
  obj : JObject
}

///|
pub struct JDoubleArray {
  obj : JObject
}

///|
/// `T` is the element wrapper (`TextView`, `JIntArray`, …).
/// Getting an element calls `T::from_jobject`; no extra array is allocated.
pub struct JObjectArray[T] {
  obj : JObject
  tag : T?
}

///|
pub fn JBooleanArray::from_jobject(obj : JObject) -> JBooleanArray {
  { obj, }
}

///|
pub fn JBooleanArray::as_jobject(self : JBooleanArray) -> JObject {
  self.obj
}

///|
pub fn JByteArray::from_jobject(obj : JObject) -> JByteArray {
  { obj, }
}

///|
pub fn JByteArray::as_jobject(self : JByteArray) -> JObject {
  self.obj
}

///|
pub fn JCharArray::from_jobject(obj : JObject) -> JCharArray {
  { obj, }
}

///|
pub fn JCharArray::as_jobject(self : JCharArray) -> JObject {
  self.obj
}

///|
pub fn JShortArray::from_jobject(obj : JObject) -> JShortArray {
  { obj, }
}

///|
pub fn JShortArray::as_jobject(self : JShortArray) -> JObject {
  self.obj
}

///|
pub fn JIntArray::from_jobject(obj : JObject) -> JIntArray {
  { obj, }
}

///|
pub fn JIntArray::as_jobject(self : JIntArray) -> JObject {
  self.obj
}

///|
pub fn JLongArray::from_jobject(obj : JObject) -> JLongArray {
  { obj, }
}

///|
pub fn JLongArray::as_jobject(self : JLongArray) -> JObject {
  self.obj
}

///|
pub fn JFloatArray::from_jobject(obj : JObject) -> JFloatArray {
  { obj, }
}

///|
pub fn JFloatArray::as_jobject(self : JFloatArray) -> JObject {
  self.obj
}

///|
pub fn JDoubleArray::from_jobject(obj : JObject) -> JDoubleArray {
  { obj, }
}

///|
pub fn JDoubleArray::as_jobject(self : JDoubleArray) -> JObject {
  self.obj
}

///|
pub fn[T] JObjectArray::from_jobject(obj : JObject) -> JObjectArray[T] {
  { obj, tag: None }
}

///|
pub fn[T] JObjectArray::as_jobject(self : JObjectArray[T]) -> JObject {
  self.obj
}

///|
pub fn[T : JavaObject] JObjectArray::get(self : JObjectArray[T], index : Int) -> T? {
  match object_array_get(self.obj, index) {
    None => None
    Some(obj) => Some(T::from_jobject(obj))
  }
}

///|
pub fn[T : JavaObject] JObjectArray::set(
  self : JObjectArray[T],
  index : Int,
  value : T?,
) -> Unit {
  match value {
    None => object_array_set(self.obj, index, None)
    Some(elem) => object_array_set(self.obj, index, Some(elem.as_jobject()))
  }
}
