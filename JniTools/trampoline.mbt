///|
/// Which `JniRuntime` invoke to call. Arity is not part of the name:
/// arguments go through `Args`. `None` only when a slot is not a JVM
/// primitive, object, or array.
pub fn invoke_name(
  desc : @JniEncode.MethodDesc,
  is_ctor : Bool,
  is_static : Bool,
) -> String? {
  if !slots_ok(desc) {
    return None
  }
  if is_ctor {
    return Some("new_object")
  }
  let base = match slot_of(desc.ret) {
    Some("void") => "void"
    Some("obj") => "obj"
    Some("bool") => "bool"
    Some("byte") => "byte"
    Some("char") => "char"
    Some("short") => "i16"
    Some("i32") => "i32"
    Some("i64") => "i64"
    Some("f32") => "f32"
    Some("f64") => "f64"
    _ => return None
  }
  if is_static {
    Some("invoke_static_" + base)
  } else {
    Some("invoke_" + base)
  }
}

///|
pub fn setter_name(ty : @JniEncode.JType) -> String? {
  match slot_of(ty) {
    Some("obj") => Some("set_obj")
    Some("bool") => Some("set_bool")
    Some("byte") => Some("set_byte")
    Some("char") => Some("set_u16")
    Some("short") => Some("set_i16")
    Some("i32") => Some("set_i32")
    Some("i64") => Some("set_i64")
    Some("f32") => Some("set_f32")
    Some("f64") => Some("set_f64")
    _ => None
  }
}

///|
fn slots_ok(desc : @JniEncode.MethodDesc) -> Bool {
  if setter_ok(desc.ret) is false && slot_of(desc.ret) != Some("void") {
    return false
  }
  let mut i = 0
  while i < desc.args.length() {
    if setter_ok(desc.args[i]) is false {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn setter_ok(ty : @JniEncode.JType) -> Bool {
  setter_name(ty) is Some(_)
}

///|
fn slot_of(ty : @JniEncode.JType) -> String? {
  match ty {
    Boolean => Some("bool")
    Byte => Some("byte")
    Char => Some("char")
    Short => Some("short")
    Int => Some("i32")
    Long => Some("i64")
    Float => Some("f32")
    Double => Some("f64")
    Void => Some("void")
    Object(_) | Array(_) => Some("obj")
  }
}
