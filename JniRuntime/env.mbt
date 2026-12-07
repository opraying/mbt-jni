///|
/// Fixed-signature JNI calls. Add a trampoline here before teaching
/// JniTools a new descriptor shape. Do not call JNIEnv from MoonBit.

///|
#borrow(env, name)
extern "C" fn jni_find_class(env : JniEnv, name : Bytes) -> NullableObject = "jni_find_class"

///|
#borrow(env, obj)
extern "C" fn jni_get_object_class(
  env : JniEnv,
  obj : JObject,
) -> NullableObject = "jni_get_object_class"

///|
#borrow(env, cls, name, sig)
extern "C" fn jni_get_method(
  env : JniEnv,
  cls : JObject,
  name : Bytes,
  sig : Bytes,
) -> JMethod = "jni_get_method"

///|
#borrow(mid)
extern "C" fn jni_method_is_null(mid : JMethod) -> Int32 = "jni_method_is_null"

///|
#borrow(obj)
extern "C" fn jni_handle(obj : JObject) -> JHandle = "jni_handle"

///|
#borrow(env, bytes)
extern "C" fn jni_new_string_utf(env : JniEnv, bytes : Bytes) -> NullableObject = "jni_new_string_utf"

///|
#borrow(env, cls, name, sig)
extern "C" fn jni_get_static_method(
  env : JniEnv,
  cls : JObject,
  name : Bytes,
  sig : Bytes,
) -> JMethod = "jni_get_static_method"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_void(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Unit = "jni_invoke_void"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_obj(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> NullableObject = "jni_invoke_obj"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_bool(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_bool"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_byte(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_byte"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_char(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_char"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_i16(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_i16"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_i32(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_i32"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_i64(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int64 = "jni_invoke_i64"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_f32(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Float = "jni_invoke_f32"

///|
#borrow(recv, mid, args)
extern "C" fn jni_invoke_f64(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Double = "jni_invoke_f64"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_void(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Unit = "jni_invoke_static_void"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_obj(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> NullableObject = "jni_invoke_static_obj"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_bool(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_static_bool"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_byte(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_static_byte"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_char(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_static_char"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_i16(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_static_i16"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_i32(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_static_i32"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_i64(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int64 = "jni_invoke_static_i64"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_f32(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Float = "jni_invoke_static_f32"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_static_f64(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Double = "jni_invoke_static_f64"

///|
#borrow(cls, mid, args)
extern "C" fn jni_invoke_new(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> NullableObject = "jni_invoke_new"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_void(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Unit = "jni_invoke_nonvirtual_void"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_obj(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> NullableObject = "jni_invoke_nonvirtual_obj"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_bool(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_nonvirtual_bool"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_byte(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_nonvirtual_byte"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_char(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_nonvirtual_char"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_i16(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_nonvirtual_i16"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_i32(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int32 = "jni_invoke_nonvirtual_i32"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_i64(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Int64 = "jni_invoke_nonvirtual_i64"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_f32(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Float = "jni_invoke_nonvirtual_f32"

///|
#borrow(recv, cls, mid, args)
extern "C" fn jni_invoke_nonvirtual_f64(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  args : FixedArray[Int64],
) -> Double = "jni_invoke_nonvirtual_f64"

///|
extern "C" fn jni_env_current() -> JniEnv = "jni_env_current"

///|
extern "C" fn jni_null_method() -> JMethod = "jni_null_method"

///|
/// Java's return value is not an error type. A pending exception stays
/// in the JNI slot; call `check_jni` only when the caller wants it.
fn bound_env() -> JniEnv {
  jni_env_current()
}

///|
fn adopt_if_ok(raw : NullableObject) -> JObject? {
  if jni_failed() != 0 {
    None
  } else {
    adopt_object(raw)
  }
}

///|
/// The class with NUL-terminated, slash-separated binary name `name`
/// (`b"java/lang/String\x00"`). `FindClass` first, then the app class loader.
/// Aborts when the class is absent.
pub fn find_class(name : Bytes) -> JObject? {
  adopt_if_ok(jni_find_class(bound_env(), name))
}

///|
/// `GetObjectClass(obj)`.
pub fn get_object_class(obj : JObject) -> JObject? {
  adopt_if_ok(jni_get_object_class(bound_env(), obj))
}

///|
/// `GetMethodID(cls, name, sig)`. Prefer `MemberCell`, which caches the id.
pub fn get_method(cls : JObject, name : Bytes, sig : Bytes) -> JMethod {
  jni_get_method(bound_env(), cls, name, sig)
}

///|
/// `NewStringUTF` from Modified UTF-8 bytes. Use `jstring` for a MoonBit `String`.
pub fn new_string(bytes : Bytes) -> JObject? {
  adopt_if_ok(jni_new_string_utf(bound_env(), bytes))
}

///|
/// `GetStaticMethodID(cls, name, sig)`. Prefer `MemberCell`, which caches the id.
pub fn get_static_method(cls : JObject, name : Bytes, sig : Bytes) -> JMethod {
  jni_get_static_method(bound_env(), cls, name, sig)
}

///|
fn arg_count(args : Args) -> Int32 {
  args.length()
}

///|
/// `CallVoidMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_void(recv : JObject, mid : JMethod, args : Args) -> Unit {
  jni_invoke_void(recv, mid, arg_count(args), args.slots())
}

///|
/// `CallObjectMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_obj(recv : JObject, mid : JMethod, args : Args) -> JObject? {
  adopt_if_ok(jni_invoke_obj(recv, mid, arg_count(args), args.slots()))
}

///|
/// `CallBooleanMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_bool(recv : JObject, mid : JMethod, args : Args) -> Bool {
  jni_invoke_bool(recv, mid, arg_count(args), args.slots()) != 0
}

///|
/// `CallByteMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_byte(recv : JObject, mid : JMethod, args : Args) -> Byte {
  jni_invoke_byte(recv, mid, arg_count(args), args.slots()).to_byte()
}

///|
/// `CallCharMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_char(recv : JObject, mid : JMethod, args : Args) -> UInt16 {
  jni_invoke_char(recv, mid, arg_count(args), args.slots()).to_uint16()
}

///|
/// `CallShortMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_i16(recv : JObject, mid : JMethod, args : Args) -> Int16 {
  Int16::from_int(jni_invoke_i16(recv, mid, arg_count(args), args.slots()))
}

///|
/// `CallIntMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_i32(recv : JObject, mid : JMethod, args : Args) -> Int32 {
  jni_invoke_i32(recv, mid, arg_count(args), args.slots())
}

///|
/// `CallLongMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_i64(recv : JObject, mid : JMethod, args : Args) -> Int64 {
  jni_invoke_i64(recv, mid, arg_count(args), args.slots())
}

///|
/// `CallFloatMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_f32(recv : JObject, mid : JMethod, args : Args) -> Float {
  jni_invoke_f32(recv, mid, arg_count(args), args.slots())
}

///|
/// `CallDoubleMethodA` on `recv`. Prefer a generated binding or `MemberCell`.
pub fn call_f64(recv : JObject, mid : JMethod, args : Args) -> Double {
  jni_invoke_f64(recv, mid, arg_count(args), args.slots())
}

///|
/// `CallStaticVoidMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_void(cls : JObject, mid : JMethod, args : Args) -> Unit {
  defer keepalive(cls)
  jni_invoke_static_void(jni_handle(cls), mid, arg_count(args), args.slots())
}

///|
/// `CallStaticObjectMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_obj(cls : JObject, mid : JMethod, args : Args) -> JObject? {
  defer keepalive(cls)
  adopt_if_ok(
    jni_invoke_static_obj(jni_handle(cls), mid, arg_count(args), args.slots()),
  )
}

///|
/// `CallStaticBooleanMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_bool(cls : JObject, mid : JMethod, args : Args) -> Bool {
  defer keepalive(cls)
  jni_invoke_static_bool(jni_handle(cls), mid, arg_count(args), args.slots()) !=
  0
}

///|
/// `CallStaticByteMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_byte(cls : JObject, mid : JMethod, args : Args) -> Byte {
  defer keepalive(cls)
  jni_invoke_static_byte(jni_handle(cls), mid, arg_count(args), args.slots()).to_byte()
}

///|
/// `CallStaticCharMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_char(cls : JObject, mid : JMethod, args : Args) -> UInt16 {
  defer keepalive(cls)
  jni_invoke_static_char(jni_handle(cls), mid, arg_count(args), args.slots()).to_uint16()
}

///|
/// `CallStaticShortMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_i16(cls : JObject, mid : JMethod, args : Args) -> Int16 {
  defer keepalive(cls)
  Int16::from_int(
    jni_invoke_static_i16(jni_handle(cls), mid, arg_count(args), args.slots()),
  )
}

///|
/// `CallStaticIntMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_i32(cls : JObject, mid : JMethod, args : Args) -> Int32 {
  defer keepalive(cls)
  jni_invoke_static_i32(jni_handle(cls), mid, arg_count(args), args.slots())
}

///|
/// `CallStaticLongMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_i64(cls : JObject, mid : JMethod, args : Args) -> Int64 {
  defer keepalive(cls)
  jni_invoke_static_i64(jni_handle(cls), mid, arg_count(args), args.slots())
}

///|
/// `CallStaticFloatMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_f32(cls : JObject, mid : JMethod, args : Args) -> Float {
  defer keepalive(cls)
  jni_invoke_static_f32(jni_handle(cls), mid, arg_count(args), args.slots())
}

///|
/// `CallStaticDoubleMethodA` on class `cls`. Prefer a generated binding or `MemberCell`.
pub fn call_static_f64(cls : JObject, mid : JMethod, args : Args) -> Double {
  defer keepalive(cls)
  jni_invoke_static_f64(jni_handle(cls), mid, arg_count(args), args.slots())
}

///|
/// `NewObjectA(cls, mid, args)`.
pub fn new_object(cls : JObject, mid : JMethod, args : Args) -> JObject? {
  defer keepalive(cls)
  adopt_if_ok(
    jni_invoke_new(jni_handle(cls), mid, arg_count(args), args.slots()),
  )
}

///|
/// `CallNonvirtualVoidMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_void(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Unit {
  jni_invoke_nonvirtual_void(recv, cls, mid, arg_count(args), args.slots())
  keepalive(cls)
}

///|
/// `CallNonvirtualObjectMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_obj(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> JObject? {
  let out = adopt_if_ok(
    jni_invoke_nonvirtual_obj(recv, cls, mid, arg_count(args), args.slots()),
  )
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualBooleanMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_bool(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Bool {
  let out = jni_invoke_nonvirtual_bool(
      recv,
      cls,
      mid,
      arg_count(args),
      args.slots(),
    ) !=
    0
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualByteMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_byte(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Byte {
  let out = jni_invoke_nonvirtual_byte(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  ).to_byte()
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualCharMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_char(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> UInt16 {
  let out = jni_invoke_nonvirtual_char(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  ).to_uint16()
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualShortMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_i16(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Int16 {
  let out = Int16::from_int(
    jni_invoke_nonvirtual_i16(recv, cls, mid, arg_count(args), args.slots()),
  )
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualIntMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_i32(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Int32 {
  let out = jni_invoke_nonvirtual_i32(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  )
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualLongMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_i64(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Int64 {
  let out = jni_invoke_nonvirtual_i64(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  )
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualFloatMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_f32(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Float {
  let out = jni_invoke_nonvirtual_f32(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  )
  keepalive(cls)
  out
}

///|
/// `CallNonvirtualDoubleMethodA` on `recv` resolved against `cls`.
pub fn call_nonvirtual_f64(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  args : Args,
) -> Double {
  let out = jni_invoke_nonvirtual_f64(
    recv,
    cls,
    mid,
    arg_count(args),
    args.slots(),
  )
  keepalive(cls)
  out
}
