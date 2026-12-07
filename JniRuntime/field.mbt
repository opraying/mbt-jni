///|
/// One resolved field id. Generated code keeps one of these per field.
/// The id is written once. Later calls do not look the field up again.
pub struct FieldCell {
  owner : Bytes
  name : Bytes
  sig : Bytes
  is_static : Bool
  mut ready : Bool
  mut cls_obj : JObject
  mut cls : JHandle
  mut fid : JField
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
  is_static : Int32,
) -> Int32 = "jni_field_available"

///|
extern "C" fn jni_null_field() -> JField = "jni_null_field"

///|
#borrow(cls, name, sig)
extern "C" fn jni_get_field_id(
  cls : JObject,
  name : Bytes,
  sig : Bytes,
  is_static : Int32,
) -> JField = "jni_get_field_id"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get(
  recv : JObject,
  fid : JField,
  kind : Int32,
  is_static : Int32,
) -> Int64 = "jni_field_get"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_static(
  recv : JHandle,
  fid : JField,
  kind : Int32,
  is_static : Int32,
) -> Int64 = "jni_field_get"

///|
#borrow(recv, fid)
extern "C" fn jni_field_set(
  recv : JObject,
  fid : JField,
  kind : Int32,
  is_static : Int32,
  bits : Int64,
) -> Unit = "jni_field_set"

///|
#borrow(recv, fid)
extern "C" fn jni_field_set_static(
  recv : JHandle,
  fid : JField,
  kind : Int32,
  is_static : Int32,
  bits : Int64,
) -> Unit = "jni_field_set"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_obj(
  recv : JObject,
  fid : JField,
  is_static : Int32,
) -> NullableObject = "jni_field_get_obj"

///|
#borrow(recv, fid)
extern "C" fn jni_field_get_static_obj(
  recv : JHandle,
  fid : JField,
  is_static : Int32,
) -> NullableObject = "jni_field_get_obj"

///|
#borrow(recv, fid, value)
extern "C" fn jni_field_set_obj(
  recv : JObject,
  fid : JField,
  is_static : Int32,
  value : JObject,
) -> Unit = "jni_field_set_obj"

///|
#borrow(recv, fid, value)
extern "C" fn jni_field_set_static_obj(
  recv : JHandle,
  fid : JField,
  is_static : Int32,
  value : JObject,
) -> Unit = "jni_field_set_obj"

///|
/// A field cell that resolves on first use. A missing field aborts with its owner, name and signature.
pub fn FieldCell::make(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> FieldCell {
  let empty = null_object()
  {
    owner,
    name,
    sig,
    is_static,
    ready: false,
    cls_obj: empty,
    cls: jni_handle(empty),
    fid: jni_null_field(),
  }
}

///|
fn FieldCell::ensure(self : FieldCell) -> Unit {
  if self.ready {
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
      self.cls_obj = cls
      self.cls = jni_handle(cls)
      self.fid = fid
      self.ready = true
    }
  }
}

///|
extern "C" fn jni_field_is_null(fid : JField) -> Int32 = "jni_field_is_null"

///|
fn FieldCell::flag_of(self : FieldCell) -> Int32 {
  if self.is_static {
    1
  } else {
    0
  }
}

///|
/// `GetBooleanField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_bool(self : FieldCell, recv : JObject) -> Bool {
  self.ensure()
  jni_field_get(recv, self.fid, 0, 0) != 0L
}

///|
/// `SetBooleanField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_bool(
  self : FieldCell,
  recv : JObject,
  value : Bool,
) -> Unit {
  self.ensure()
  let bits = if value { 1L } else { 0L }
  jni_field_set(recv, self.fid, 0, 0, bits)
}

///|
/// `GetByteField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_byte(self : FieldCell, recv : JObject) -> Byte {
  self.ensure()
  Int16::from_int(jni_field_get(recv, self.fid, 1, 0).to_int()).to_byte()
}

///|
/// `SetByteField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_byte(
  self : FieldCell,
  recv : JObject,
  value : Byte,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 1, 0, value.to_int().to_int64())
}

///|
/// `GetCharField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_char(self : FieldCell, recv : JObject) -> UInt16 {
  self.ensure()
  jni_field_get(recv, self.fid, 2, 0).to_int().to_uint16()
}

///|
/// `SetCharField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_char(
  self : FieldCell,
  recv : JObject,
  value : UInt16,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 2, 0, UInt16::to_int(value).to_int64())
}

///|
/// `GetShortField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_i16(self : FieldCell, recv : JObject) -> Int16 {
  self.ensure()
  Int16::from_int(jni_field_get(recv, self.fid, 3, 0).to_int())
}

///|
/// `SetShortField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_i16(
  self : FieldCell,
  recv : JObject,
  value : Int16,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 3, 0, value.to_int().to_int64())
}

///|
/// `GetIntField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_i32(self : FieldCell, recv : JObject) -> Int32 {
  self.ensure()
  jni_field_get(recv, self.fid, 4, 0).to_int()
}

///|
/// `SetIntField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_i32(
  self : FieldCell,
  recv : JObject,
  value : Int32,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 4, 0, value.to_int64())
}

///|
/// `GetLongField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_i64(self : FieldCell, recv : JObject) -> Int64 {
  self.ensure()
  jni_field_get(recv, self.fid, 5, 0)
}

///|
/// `SetLongField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_i64(
  self : FieldCell,
  recv : JObject,
  value : Int64,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 5, 0, value)
}

///|
/// `GetFloatField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_f32(self : FieldCell, recv : JObject) -> Float {
  self.ensure()
  Float::reinterpret_from_uint(
    jni_field_get(recv, self.fid, 6, 0).reinterpret_as_uint64().to_uint(),
  )
}

///|
/// `SetFloatField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_f32(
  self : FieldCell,
  recv : JObject,
  value : Float,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 6, 0, value.reinterpret_as_uint().to_int64())
}

///|
/// `GetDoubleField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_f64(self : FieldCell, recv : JObject) -> Double {
  self.ensure()
  jni_field_get(recv, self.fid, 7, 0).reinterpret_as_double()
}

///|
/// `SetDoubleField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_f64(
  self : FieldCell,
  recv : JObject,
  value : Double,
) -> Unit {
  self.ensure()
  jni_field_set(recv, self.fid, 7, 0, value.reinterpret_as_int64())
}

///|
/// `GetObjectField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::get_obj(self : FieldCell, recv : JObject) -> JObject? {
  self.ensure()
  adopt_object(jni_field_get_obj(recv, self.fid, 0))
}

///|
/// `SetObjectField` on `recv`. Resolves the field id on first use.
pub fn FieldCell::set_obj(
  self : FieldCell,
  recv : JObject,
  value : JObject?,
) -> Unit {
  self.ensure()
  match value {
    Some(obj) => {
      jni_field_set_obj(recv, self.fid, 0, obj)
      let _hold = obj
      ignore(_hold)
    }
    None => jni_field_set_obj(recv, self.fid, 0, null_object())
  }
}

///|
/// `GetStaticBooleanField`. Resolves the field id on first use.
pub fn FieldCell::get_static_bool(self : FieldCell) -> Bool {
  self.ensure()
  jni_field_get_static(self.cls, self.fid, 0, self.flag_of()) != 0L
}

///|
/// `SetStaticBooleanField`. Resolves the field id on first use.
pub fn FieldCell::set_static_bool(self : FieldCell, value : Bool) -> Unit {
  self.ensure()
  let bits = if value { 1L } else { 0L }
  jni_field_set_static(self.cls, self.fid, 0, self.flag_of(), bits)
}

///|
/// `GetStaticIntField`. Resolves the field id on first use.
pub fn FieldCell::get_static_i32(self : FieldCell) -> Int32 {
  self.ensure()
  jni_field_get_static(self.cls, self.fid, 4, self.flag_of()).to_int()
}

///|
/// `SetStaticIntField`. Resolves the field id on first use.
pub fn FieldCell::set_static_i32(self : FieldCell, value : Int32) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls, self.fid, 4, self.flag_of(), value.to_int64())
}

///|
/// `GetStaticLongField`. Resolves the field id on first use.
pub fn FieldCell::get_static_i64(self : FieldCell) -> Int64 {
  self.ensure()
  jni_field_get_static(self.cls, self.fid, 5, self.flag_of())
}

///|
/// `SetStaticLongField`. Resolves the field id on first use.
pub fn FieldCell::set_static_i64(self : FieldCell, value : Int64) -> Unit {
  self.ensure()
  jni_field_set_static(self.cls, self.fid, 5, self.flag_of(), value)
}

///|
/// `GetStaticObjectField`. Resolves the field id on first use.
pub fn FieldCell::get_static_obj(self : FieldCell) -> JObject? {
  self.ensure()
  adopt_object(jni_field_get_static_obj(self.cls, self.fid, self.flag_of()))
}

///|
/// `GetStaticByteField`. Resolves the field id on first use.
pub fn FieldCell::get_static_byte(self : FieldCell) -> Byte {
  self.ensure()
  Int16::from_int(
    jni_field_get_static(self.cls, self.fid, 1, self.flag_of()).to_int(),
  ).to_byte()
}

///|
/// `SetStaticByteField`. Resolves the field id on first use.
pub fn FieldCell::set_static_byte(self : FieldCell, value : Byte) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls,
    self.fid,
    1,
    self.flag_of(),
    value.to_int().to_int64(),
  )
}

///|
/// `GetStaticCharField`. Resolves the field id on first use.
pub fn FieldCell::get_static_char(self : FieldCell) -> UInt16 {
  self.ensure()
  jni_field_get_static(self.cls, self.fid, 2, self.flag_of())
  .to_int()
  .to_uint16()
}

///|
/// `SetStaticCharField`. Resolves the field id on first use.
pub fn FieldCell::set_static_char(self : FieldCell, value : UInt16) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls,
    self.fid,
    2,
    self.flag_of(),
    UInt16::to_int(value).to_int64(),
  )
}

///|
/// `GetStaticShortField`. Resolves the field id on first use.
pub fn FieldCell::get_static_i16(self : FieldCell) -> Int16 {
  self.ensure()
  Int16::from_int(
    jni_field_get_static(self.cls, self.fid, 3, self.flag_of()).to_int(),
  )
}

///|
/// `SetStaticShortField`. Resolves the field id on first use.
pub fn FieldCell::set_static_i16(self : FieldCell, value : Int16) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls,
    self.fid,
    3,
    self.flag_of(),
    value.to_int().to_int64(),
  )
}

///|
/// `GetStaticFloatField`. Resolves the field id on first use.
pub fn FieldCell::get_static_f32(self : FieldCell) -> Float {
  self.ensure()
  Float::reinterpret_from_uint(
    jni_field_get_static(self.cls, self.fid, 6, self.flag_of())
    .reinterpret_as_uint64()
    .to_uint(),
  )
}

///|
/// `SetStaticFloatField`. Resolves the field id on first use.
pub fn FieldCell::set_static_f32(self : FieldCell, value : Float) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls,
    self.fid,
    6,
    self.flag_of(),
    value.reinterpret_as_uint().to_int64(),
  )
}

///|
/// `GetStaticDoubleField`. Resolves the field id on first use.
pub fn FieldCell::get_static_f64(self : FieldCell) -> Double {
  self.ensure()
  jni_field_get_static(self.cls, self.fid, 7, self.flag_of()).reinterpret_as_double()
}

///|
/// `SetStaticDoubleField`. Resolves the field id on first use.
pub fn FieldCell::set_static_f64(self : FieldCell, value : Double) -> Unit {
  self.ensure()
  jni_field_set_static(
    self.cls,
    self.fid,
    7,
    self.flag_of(),
    value.reinterpret_as_int64(),
  )
}

///|
/// `SetStaticObjectField`. Resolves the field id on first use.
pub fn FieldCell::set_static_obj(self : FieldCell, value : JObject?) -> Unit {
  self.ensure()
  match value {
    Some(obj) => {
      jni_field_set_static_obj(self.cls, self.fid, self.flag_of(), obj)
      let _hold = obj
      ignore(_hold)
    }
    None =>
      jni_field_set_static_obj(
        self.cls,
        self.fid,
        self.flag_of(),
        null_object(),
      )
  }
}
