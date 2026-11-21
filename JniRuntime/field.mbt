///|
/// One resolved field id. Generated code keeps one of these per field.
/// The id is written once. Later calls do not look the field up again.
pub struct FieldCell {
  owner : Bytes
  name : Bytes
  sig : Bytes
  is_static : Bool
  ready : @ref.Ref[Bool]
  cls : @ref.Ref[JHandle]
  fid : @ref.Ref[JField]
}

///|
/// False when this class or field is absent. Does not abort.
pub fn field_available(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> Bool {
  let flag = if is_static { 1 } else { 0 }
  jni_field_available(owner, name, sig, flag) != 0
}

///|
#borrow(owner, name, sig)
extern "C" fn jni_field_available(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Int,
) -> Int = "jni_field_available"

///|
extern "C" fn jni_null_field() -> JField = "jni_null_field"

///|
#borrow(cls, name, sig)
extern "C" fn jni_get_field_id(
  cls : JObject,
  name : Bytes,
  sig : Bytes,
  is_static : Int,
) -> JField = "jni_get_field_id"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get(
  recv : JObject,
  fid : JField,
  kind : Int,
  is_static : Int,
) -> Int64 = "jni_field_get"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_static(
  recv : JHandle,
  fid : JField,
  kind : Int,
  is_static : Int,
) -> Int64 = "jni_field_get"

///|
#borrow(recv, fid)
extern "C" fn jni_field_set(
  recv : JObject,
  fid : JField,
  kind : Int,
  is_static : Int,
  bits : Int64,
) -> Unit = "jni_field_set"

///|
#borrow(recv, fid)
extern "C" fn jni_field_set_static(
  recv : JHandle,
  fid : JField,
  kind : Int,
  is_static : Int,
  bits : Int64,
) -> Unit = "jni_field_set"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_obj(
  recv : JObject,
  fid : JField,
  is_static : Int,
) -> NullableObject = "jni_field_get_obj"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_static_obj(
  recv : JHandle,
  fid : JField,
  is_static : Int,
) -> NullableObject = "jni_field_get_obj"

///|
#borrow(recv, fid, value)
extern "C" fn jni_field_set_obj(
  recv : JObject,
  fid : JField,
  is_static : Int,
  value : JObject,
) -> Unit = "jni_field_set_obj"

///|
#borrow(recv, fid, value)
extern "C" fn jni_field_set_static_obj(
  recv : JHandle,
  fid : JField,
  is_static : Int,
  value : JObject,
) -> Unit = "jni_field_set_obj"

///|
pub fn FieldCell::make(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> FieldCell {
  {
    owner,
    name,
    sig,
    is_static,
    ready: @ref.Ref(false),
    cls: @ref.Ref(jni_handle(jni_null_object())),
    fid: @ref.Ref(jni_null_field()),
  }
}

///|
fn FieldCell::ensure(self : FieldCell) -> Unit {
  if self.ready.val {
    return
  }
  match class_of(self.owner) {
    None => jni_abort_member(b"field", self.owner, self.name, self.sig)
    Some(cls) => {
      let flag = if self.is_static { 1 } else { 0 }
      let fid = jni_get_field_id(cls, self.name, self.sig, flag)
      if jni_field_is_null(fid) != 0 {
        jni_abort_member(b"field", self.owner, self.name, self.sig)
      }
      self.cls.val = jni_handle(cls)
      self.fid.val = fid
      self.ready.val = true
    }
  }
}

///|
extern "C" fn jni_field_is_null(fid : JField) -> Int = "jni_field_is_null"

///|
fn FieldCell::flag_of(self : FieldCell) -> Int {
  if self.is_static {
    1
  } else {
    0
  }
}

///|
pub fn FieldCell::get_bool(self : FieldCell, recv : JObject) -> Bool {
  self.ensure()
  jni_field_get(recv, self.fid.val, 0, 0) != 0L
}

///|
pub fn FieldCell::set_bool(self : FieldCell, recv : JObject, value : Bool) -> Unit {
  self.ensure()
  let bits = if value { 1L } else { 0L }
  jni_field_set(recv, self.fid.val, 0, 0, bits)
}

///|
pub fn FieldCell::get_byte(self : FieldCell, recv : JObject) -> Byte {
  self.ensure()
  Int16::from_int(jni_field_get(recv, self.fid.val, 1, 0).to_int()).to_byte()
}

///|
pub fn FieldCell::set_byte(self : FieldCell, recv : JObject, value : Byte) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 1, 0, value.to_int().to_int64())
}

///|
pub fn FieldCell::get_char(self : FieldCell, recv : JObject) -> UInt16 {
  self.ensure()
  jni_field_get(recv, self.fid.val, 2, 0).to_int().to_uint16()
}

///|
pub fn FieldCell::set_char(self : FieldCell, recv : JObject, value : UInt16) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 2, 0, UInt16::to_int(value).to_int64())
}

///|
pub fn FieldCell::get_i16(self : FieldCell, recv : JObject) -> Int16 {
  self.ensure()
  Int16::from_int(jni_field_get(recv, self.fid.val, 3, 0).to_int())
}

///|
pub fn FieldCell::set_i16(self : FieldCell, recv : JObject, value : Int16) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 3, 0, value.to_int().to_int64())
}

///|
pub fn FieldCell::get_i32(self : FieldCell, recv : JObject) -> Int {
  self.ensure()
  jni_field_get(recv, self.fid.val, 4, 0).to_int()
}

///|
pub fn FieldCell::set_i32(self : FieldCell, recv : JObject, value : Int) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 4, 0, value.to_int64())
}

///|
pub fn FieldCell::get_i64(self : FieldCell, recv : JObject) -> Int64 {
  self.ensure()
  jni_field_get(recv, self.fid.val, 5, 0)
}

///|
pub fn FieldCell::set_i64(self : FieldCell, recv : JObject, value : Int64) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 5, 0, value)
}

///|
pub fn FieldCell::get_f32(self : FieldCell, recv : JObject) -> Float {
  self.ensure()
  Float::reinterpret_from_uint(
    jni_field_get(recv, self.fid.val, 6, 0).reinterpret_as_uint64().to_uint(),
  )
}

///|
pub fn FieldCell::set_f32(self : FieldCell, recv : JObject, value : Float) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 6, 0, value.reinterpret_as_uint().to_int64())
}

///|
pub fn FieldCell::get_f64(self : FieldCell, recv : JObject) -> Double {
  self.ensure()
  jni_field_get(recv, self.fid.val, 7, 0).reinterpret_as_double()
}

///|
pub fn FieldCell::set_f64(self : FieldCell, recv : JObject, value : Double) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid.val, 7, 0, value.reinterpret_as_int64())
}

///|
pub fn FieldCell::get_obj(self : FieldCell, recv : JObject) -> JObject? {
  self.ensure()
  adopt_object(jni_field_get_obj(recv, self.fid.val, 0))
}

///|
pub fn FieldCell::set_obj(self : FieldCell, recv : JObject, value : JObject?) -> Unit {
  self.ensure()
  match value {
    Some(obj) => {
      jni_field_set_obj(recv, self.fid.val, 0, obj)
      let _hold = obj
      ignore(_hold)
    }
    None => jni_field_set_obj(recv, self.fid.val, 0, jni_null_object())
  }
}

///|
pub fn FieldCell::get_static_bool(self : FieldCell) -> Bool {
  self.ensure()
  jni_field_get_static(self.cls.val, self.fid.val, 0, self.flag_of()) != 0L
}

///|
pub fn FieldCell::set_static_bool(self : FieldCell, value : Bool) -> Unit {
  self.ensure()
  let bits = if value { 1L } else { 0L }
  jni_field_set_static(self.cls.val, self.fid.val, 0, self.flag_of(), bits)
}

///|
pub fn FieldCell::get_static_i32(self : FieldCell) -> Int {
  self.ensure()
  jni_field_get_static(self.cls.val, self.fid.val, 4, self.flag_of()).to_int()
}

///|
pub fn FieldCell::set_static_i32(self : FieldCell, value : Int) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls.val, self.fid.val, 4, self.flag_of(), value.to_int64())
}

///|
pub fn FieldCell::get_static_i64(self : FieldCell) -> Int64 {
  self.ensure()
  jni_field_get_static(self.cls.val, self.fid.val, 5, self.flag_of())
}

///|
pub fn FieldCell::set_static_i64(self : FieldCell, value : Int64) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls.val, self.fid.val, 5, self.flag_of(), value)
}

///|
pub fn FieldCell::get_static_obj(self : FieldCell) -> JObject? {
  self.ensure()
  adopt_object(jni_field_get_static_obj(self.cls.val, self.fid.val, self.flag_of()))
}

///|
pub fn FieldCell::get_static_byte(self : FieldCell) -> Byte {
  self.ensure()
  Int16::from_int(jni_field_get_static(self.cls.val, self.fid.val, 1, self.flag_of()).to_int()).to_byte()
}

///|
pub fn FieldCell::set_static_byte(self : FieldCell, value : Byte) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls.val, self.fid.val, 1, self.flag_of(), value.to_int().to_int64())
}

///|
pub fn FieldCell::get_static_char(self : FieldCell) -> UInt16 {
  self.ensure()
  jni_field_get_static(self.cls.val, self.fid.val, 2, self.flag_of()).to_int().to_uint16()
}

///|
pub fn FieldCell::set_static_char(self : FieldCell, value : UInt16) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls.val,
    self.fid.val,
    2,
    self.flag_of(),
    UInt16::to_int(value).to_int64(),
  )
}

///|
pub fn FieldCell::get_static_i16(self : FieldCell) -> Int16 {
  self.ensure()
  Int16::from_int(jni_field_get_static(self.cls.val, self.fid.val, 3, self.flag_of()).to_int())
}

///|
pub fn FieldCell::set_static_i16(self : FieldCell, value : Int16) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls.val, self.fid.val, 3, self.flag_of(), value.to_int().to_int64())
}

///|
pub fn FieldCell::get_static_f32(self : FieldCell) -> Float {
  self.ensure()
  Float::reinterpret_from_uint(
    jni_field_get_static(self.cls.val, self.fid.val, 6, self.flag_of()).reinterpret_as_uint64().to_uint(),
  )
}

///|
pub fn FieldCell::set_static_f32(self : FieldCell, value : Float) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls.val,
    self.fid.val,
    6,
    self.flag_of(),
    value.reinterpret_as_uint().to_int64(),
  )
}

///|
pub fn FieldCell::get_static_f64(self : FieldCell) -> Double {
  self.ensure()
  jni_field_get_static(self.cls.val, self.fid.val, 7, self.flag_of()).reinterpret_as_double()
}

///|
pub fn FieldCell::set_static_f64(self : FieldCell, value : Double) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls.val, self.fid.val, 7, self.flag_of(), value.reinterpret_as_int64())
}

///|
pub fn FieldCell::set_static_obj(self : FieldCell, value : JObject?) -> Unit {
  self.ensure()
  match value {
    Some(obj) => {
      jni_field_set_static_obj(self.cls.val, self.fid.val, self.flag_of(), obj)
      let _hold = obj
      ignore(_hold)
    }
    None =>
      jni_field_set_static_obj(self.cls.val, self.fid.val, self.flag_of(), jni_null_object())
  }
}
