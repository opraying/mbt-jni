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

///|
/// Direct zero-`Args` invoker name on `MemberCell` for 0-argument methods/ctors.
pub fn fast_invoke_0(
  ret : @JniEncode.JType,
  is_ctor : Bool,
  is_static : Bool,
  ret_is_string : Bool,
) -> String {
  if is_ctor {
    return "invoke_new_0"
  }
  if ret_is_string {
    return if is_static { "invoke_static_string_0" } else { "invoke_string_0" }
  }
  let base = match slot_of(ret) {
    Some("short") => "i16"
    Some(s) => s
    None => "void"
  }
  if is_static {
    "invoke_static_" + base + "_0"
  } else {
    "invoke_" + base + "_0"
  }
}

///|
/// Direct zero-`Args` invoker name on `MemberCell` for supported 1-arg signatures.
pub fn fast_invoke_1(
  ret : @JniEncode.JType,
  arg0 : @JniEncode.JType,
  is_ctor : Bool,
  is_static : Bool,
  ret_is_string : Bool,
) -> String? {
  let arg_tag = match arg0 {
    Int => Some("i32")
    Long => Some("i64")
    Float => Some("f32")
    Double => Some("f64")
    Boolean => Some("bool")
    Object(_) | Array(_) => Some("obj")
    _ => None
  }
  match (is_ctor, is_static, ret_is_string, slot_of(ret), arg_tag) {
    (true, _, _, _, Some("i32")) => Some("invoke_new_i32")
    (true, _, _, _, Some("obj")) => Some("invoke_new_obj")
    (false, false, true, _, Some("i32")) => Some("invoke_string_i32")
    (false, false, true, _, Some("obj")) => Some("invoke_string_obj")
    (false, false, false, Some("void"), Some(a)) => Some("invoke_void_" + a)
    (false, false, false, Some("obj"), Some("i32" | "i64" | "obj" as a)) =>
      Some("invoke_obj_" + a)
    (false, false, false, Some("bool"), Some("i32" | "obj" as a)) =>
      Some("invoke_bool_" + a)
    (false, false, false, Some("i32"), Some("i32" | "obj" as a)) =>
      Some("invoke_i32_" + a)
    (false, false, false, Some("i64"), Some("i32" | "obj" as a)) =>
      Some("invoke_i64_" + a)
    (false, false, false, Some("f32"), Some("i32")) => Some("invoke_f32_i32")
    (false, false, false, Some("f64"), Some("i32")) => Some("invoke_f64_i32")
    (false, false, false, Some("char"), Some("i32")) => Some("invoke_char_i32")
    (false, true, true, _, Some("i32")) => Some("invoke_static_string_i32")
    (false, true, true, _, Some("obj")) => Some("invoke_static_string_obj")
    (false, true, false, Some("void"), Some("i32" | "obj" as a)) =>
      Some("invoke_static_void_" + a)
    (false, true, false, Some("obj"), Some("i32" | "obj" as a)) =>
      Some("invoke_static_obj_" + a)
    (false, true, false, Some("bool"), Some("obj")) =>
      Some("invoke_static_bool_obj")
    (false, true, false, Some("i32"), Some("obj")) =>
      Some("invoke_static_i32_obj")
    _ => None
  }
}

///|
fn fast_arg_tag(ty : @JniEncode.JType) -> String? {
  match ty {
    Int => Some("i32")
    Long => Some("i64")
    Float => Some("f32")
    Double => Some("f64")
    Boolean => Some("bool")
    Object(_) | Array(_) => Some("obj")
    _ => None
  }
}

///|
/// Direct zero-`Args` invoker name on `MemberCell` for hot 2..5-arg instance
/// signatures (`View.measure`, `View.layout`, `Canvas.drawRect`, `Bundle.getInt`, etc.).
pub fn fast_invoke_n(
  ret : @JniEncode.JType,
  args : Array[@JniEncode.JType],
  is_ctor : Bool,
  is_static : Bool,
  ret_is_string : Bool,
) -> String? {
  if is_ctor || is_static {
    return None
  }
  let n = args.length()
  if n == 2 {
    match
      (
        ret_is_string,
        slot_of(ret),
        fast_arg_tag(args[0]),
        fast_arg_tag(args[1]),
      ) {
      (false, Some("void"), Some("i32"), Some("i32")) =>
        Some("invoke_void_i32_i32")
      (false, Some("void"), Some("i32"), Some("f32")) =>
        Some("invoke_void_i32_f32")
      (false, Some("void"), Some("f32"), Some("f32")) =>
        Some("invoke_void_f32_f32")
      (false, Some("void"), Some("i32"), Some("obj")) =>
        Some("invoke_void_i32_obj")
      (false, Some("void"), Some("obj"), Some("i32")) =>
        Some("invoke_void_obj_i32")
      (false, Some("void"), Some("obj"), Some("obj")) =>
        Some("invoke_void_obj_obj")
      (false, Some("i32"), Some("i32"), Some("i32")) =>
        Some("invoke_i32_i32_i32")
      (false, Some("i32"), Some("obj"), Some("i32")) =>
        Some("invoke_i32_obj_i32")
      (false, Some("bool"), Some("obj"), Some("bool")) =>
        Some("invoke_bool_obj_bool")
      (false, Some("obj"), Some("i32"), Some("i32")) =>
        Some("invoke_obj_i32_i32")
      (false, Some("obj"), Some("i32"), Some("obj")) =>
        Some("invoke_obj_i32_obj")
      (false, Some("obj"), Some("obj"), Some("obj")) =>
        Some("invoke_obj_obj_obj")
      (true, _, Some("i32"), Some("i32")) => Some("invoke_string_i32_i32")
      (true, _, Some("obj"), Some("obj")) => Some("invoke_string_obj_obj")
      _ => None
    }
  } else if n == 3 {
    match
      (
        ret_is_string,
        slot_of(ret),
        fast_arg_tag(args[0]),
        fast_arg_tag(args[1]),
        fast_arg_tag(args[2]),
      ) {
      (false, Some("void"), Some("obj"), Some("i32"), Some("i32")) =>
        Some("invoke_void_obj_i32_i32")
      _ => None
    }
  } else if n == 4 {
    match
      (
        ret_is_string,
        slot_of(ret),
        fast_arg_tag(args[0]),
        fast_arg_tag(args[1]),
        fast_arg_tag(args[2]),
        fast_arg_tag(args[3]),
      ) {
      (false, Some("void"), Some("i32"), Some("i32"), Some("i32"), Some("i32")) =>
        Some("invoke_void_i32_i32_i32_i32")
      (false, Some("void"), Some("f32"), Some("f32"), Some("f32"), Some("f32")) =>
        Some("invoke_void_f32_f32_f32_f32")
      _ => None
    }
  } else if n == 5 {
    match
      (
        ret_is_string,
        slot_of(ret),
        fast_arg_tag(args[0]),
        fast_arg_tag(args[1]),
        fast_arg_tag(args[2]),
        fast_arg_tag(args[3]),
        fast_arg_tag(args[4]),
      ) {
      (
        false,
        Some("void"),
        Some("f32"),
        Some("f32"),
        Some("f32"),
        Some("f32"),
        Some("obj"),
      ) => Some("invoke_void_f32_f32_f32_f32_obj")
      _ => None
    }
  } else {
    None
  }
}
