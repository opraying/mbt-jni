///|
/// Emit one wrapper struct plus every method `emit_method` accepts.
/// An empty list emits nothing. Descriptors that do not parse are skipped.
pub fn emit_class(methods : Array[MethodIr]) -> String {
  if methods.length() == 0 {
    return ""
  }
  emit_wrapper(methods[0].owner, "", [], methods, [])
}

///|
/// Same as `emit_class`, plus `JavaObject`, upcasts, and fields.
/// `static final` fields with a ConstantValue become MoonBit constants.
/// Other public fields become a getter and a setter on one `FieldCell`.
/// Upcasts rebuild the parent struct. They do not call JNI.
pub fn emit_wrapper(
  owner : String,
  super_name : String,
  interfaces : Array[String],
  methods : Array[MethodIr],
  fields : Array[ClassField],
) -> String {
  if methods.length() == 0 && fields.length() == 0 {
    return ""
  }
  let ty = simple_type_name(owner)
  let (_, full) = gen_parts(owner, ty)
  let has_tap = methods.iter().any(m => fn_name(m) == "tap" || m.name == "tap") ||
    fields.iter().any(f => f.name == "tap")
  let buf = StringBuilder()
  buf.write_string("pub struct " + full + "(@JniRuntime.JObject)\n\n")
  buf.write_string(emit_java_object(ty, owner, include_tap=!has_tap))
  if super_name != "" {
    buf.write_string(emit_upcast(ty, super_name))
  }
  let mut i = 0
  while i < interfaces.length() {
    buf.write_string(emit_upcast(ty, interfaces[i]))
    i = i + 1
  }
  i = 0
  while i < fields.length() {
    buf.write_string(emit_field(owner, fields[i]))
    i = i + 1
  }
  i = 0
  while i < methods.length() {
    match emit_method(methods[i]) {
      Some(src) => buf.write_string(src)
      None => ()
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn emit_java_object(
  ty : String,
  owner : String,
  include_tap~ : Bool = true,
) -> String {
  let (clause, full) = gen_parts(owner, ty)
  let head = "pub impl" + clause + " "
  let java_obj_methods = if include_tap {
    "as_jobject, from_jobject, static_class_name, tap"
  } else {
    "as_jobject, from_jobject, static_class_name"
  }
  head +
  "@JniRuntime.JavaObject for " +
  full +
  " with as_jobject(self) {\n  self.0\n}\n\n" +
  head +
  "@JniRuntime.JavaObject for " +
  full +
  " with from_jobject(obj) {\n  " +
  ty +
  "(obj)\n}\n\n" +
  head +
  "@JniRuntime.JavaObject for " +
  full +
  " with static_class_name() {\n  Some(b\"" +
  owner +
  "\")\n}\n\n" +
  head +
  "Eq for " +
  full +
  " with equal(self, other) {\n  self.0 == other.0\n}\n\n" +
  head +
  "Hash for " +
  full +
  " with hash_combine(self, hasher) {\n  hasher.combine_int(self.0.hash())\n}\n\n" +
  head +
  "Show for " +
  full +
  " with output(self, logger) {\n  logger.write_string(self.0.to_string())\n}\n\n" +
  "pub extend " +
  ty +
  " with @JniRuntime.JavaObject::{" +
  java_obj_methods +
  "}\n\n" +
  "pub extend " +
  ty +
  " with Eq::{equal, not_equal}\n\n" +
  "pub extend " +
  ty +
  " with Hash::{hash_combine, hash}\n\n" +
  "pub extend " +
  ty +
  " with Show::{output, to_string}\n\n" +
  head +
  "@debug.Debug for " +
  full +
  " with to_repr(self) {\n  @debug.Repr::opaque_(\"" +
  ty +
  "\", @debug.Repr::literal(self.0.to_string()))\n}\n\n" +
  "pub extend " +
  ty +
  " with @debug.Debug::{to_repr}\n\n"
}

///|
/// `("[K, V]", "Map[K, V]")` for a generic class, `("", ty)` otherwise.
fn gen_parts(owner : String, ty : String) -> (String, String) {
  let vars = class_vars(owner)
  if vars.length() == 0 {
    ("", ty)
  } else {
    let clause = "[" + vars.join(", ") + "]"
    (clause, ty + clause)
  }
}

///|
fn emit_upcast(ty : String, parent : String) -> String {
  let parent_ty = simple_type_name(parent)
  "pub fn " +
  ty +
  "::as_" +
  snake(parent_ty) +
  "(self : " +
  ty +
  ") -> " +
  parent_ty +
  " {\n  " +
  parent_ty +
  "::from_jobject(self.0)\n}\n\n"
}

///|
fn emit_field(owner : String, field : ClassField) -> String {
  if !field.is_public {
    return ""
  }
  let ty = simple_type_name(owner)
  match field.constant {
    Some(value) =>
      if field.is_static && field.is_final {
        let src = emit_constant(field.name, field.descriptor, value)
        if src == "" {
          emit_field_access(ty, owner, field)
        } else {
          src
        }
      } else {
        emit_field_access(ty, owner, field)
      }
    None => emit_field_access(ty, owner, field)
  }
}

///|
fn emit_constant(
  name : String,
  descriptor : String,
  value : FieldValue,
) -> String {
  match moon_const(descriptor, value) {
    None => ""
    Some((ty, literal)) =>
      "pub const " + name + " : " + ty + " = " + literal + "\n\n"
  }
}

///|
fn moon_const(descriptor : String, value : FieldValue) -> (String, String)? {
  match value {
    Int(n) =>
      if descriptor == "Z" {
        Some(("Bool", if n == 0 { "false" } else { "true" }))
      } else if descriptor == "B" || descriptor == "C" || descriptor == "S" {
        None
      } else {
        Some((const_type(descriptor), n.to_string()))
      }
    Long(n) => Some(("Int64", n.to_string() + "L"))
    FloatBits(_) => None
    DoubleBits(_) => None
    Str(text) => Some(("String", "\"" + escape_moon_string(text) + "\""))
  }
}

///|
fn escape_moon_string(text : String) -> String {
  let chars = text.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '\\' || c == '"' {
      buf.write_char('\\')
      buf.write_char(c)
    } else if c == '\n' {
      buf.write_string("\\n")
    } else if c == '\r' {
      buf.write_string("\\r")
    } else if c == '\t' {
      buf.write_string("\\t")
    } else {
      buf.write_char(c)
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn const_type(descriptor : String) -> String {
  if descriptor == "Z" {
    "Bool"
  } else if descriptor == "B" {
    "Byte"
  } else if descriptor == "C" {
    "UInt16"
  } else if descriptor == "S" {
    "Int16"
  } else if descriptor == "J" {
    "Int64"
  } else if descriptor == "F" {
    "Float"
  } else if descriptor == "D" {
    "Double"
  } else {
    "Int"
  }
}

///|
fn emit_field_access(ty : String, owner : String, field : ClassField) -> String {
  let cell = "f_" + ty + "_" + snake(field.name)
  let static_flag = if field.is_static { "true" } else { "false" }
  let buf = StringBuilder()
  buf.write_string(
    "let " +
    cell +
    " : @JniRuntime.FieldCell = @JniRuntime.FieldCell::make(b\"" +
    owner +
    "\", b\"" +
    field.name +
    "\", b\"" +
    field.descriptor +
    "\", " +
    static_flag +
    ")\n",
  )
  let access = field_access(field.descriptor)
  if field.is_static {
    buf.write_string(
      "pub fn " +
      ty +
      "::get_" +
      snake(field.name) +
      "() -> " +
      access.ret +
      " {\n  " +
      cell +
      "." +
      access.get_static +
      "()\n}\n\n",
    )
    buf.write_string(
      "pub fn " +
      ty +
      "::set_" +
      snake(field.name) +
      "(value : " +
      access.ret +
      ") -> Unit {\n  " +
      cell +
      "." +
      access.set_static +
      "(value)\n}\n\n",
    )
  } else {
    buf.write_string(
      "pub fn " +
      ty +
      "::get_" +
      snake(field.name) +
      "(self : " +
      ty +
      ") -> " +
      access.ret +
      " {\n  " +
      cell +
      "." +
      access.get +
      "(self.0)\n}\n\n",
    )
    buf.write_string(
      "pub fn " +
      ty +
      "::set_" +
      snake(field.name) +
      "(self : " +
      ty +
      ", value : " +
      access.ret +
      ") -> Unit {\n  " +
      cell +
      "." +
      access.set +
      "(self.0, value)\n}\n\n",
    )
  }
  buf.to_string()
}

///|
priv struct FieldAccess {
  ret : String
  get : String
  set : String
  get_static : String
  set_static : String
}

///|
fn field_access(descriptor : String) -> FieldAccess {
  let chars = descriptor.to_array()
  let head = if chars.length() == 0 { 'I' } else { chars[0] }
  if head == 'Z' {
    {
      ret: "Bool",
      get: "get_bool",
      set: "set_bool",
      get_static: "get_static_bool",
      set_static: "set_static_bool",
    }
  } else if head == 'B' {
    {
      ret: "Byte",
      get: "get_byte",
      set: "set_byte",
      get_static: "get_static_byte",
      set_static: "set_static_byte",
    }
  } else if head == 'C' {
    {
      ret: "UInt16",
      get: "get_char",
      set: "set_char",
      get_static: "get_static_char",
      set_static: "set_static_char",
    }
  } else if head == 'S' {
    {
      ret: "Int16",
      get: "get_i16",
      set: "set_i16",
      get_static: "get_static_i16",
      set_static: "set_static_i16",
    }
  } else if head == 'J' {
    {
      ret: "Int64",
      get: "get_i64",
      set: "set_i64",
      get_static: "get_static_i64",
      set_static: "set_static_i64",
    }
  } else if head == 'F' {
    {
      ret: "Float",
      get: "get_f32",
      set: "set_f32",
      get_static: "get_static_f32",
      set_static: "set_static_f32",
    }
  } else if head == 'D' {
    {
      ret: "Double",
      get: "get_f64",
      set: "set_f64",
      get_static: "get_static_f64",
      set_static: "set_static_f64",
    }
  } else if head == 'L' || head == '[' {
    {
      ret: "@JniRuntime.JObject?",
      get: "get_obj",
      set: "set_obj",
      get_static: "get_static_obj",
      set_static: "set_static_obj",
    }
  } else {
    {
      ret: "Int",
      get: "get_i32",
      set: "set_i32",
      get_static: "get_static_i32",
      set_static: "set_static_i32",
    }
  }
}

///|
/// Simple name after the last `/`. Local copy of the private helper in emit.mbt.
fn simple_type_name(owner : String) -> String {
  let chars = owner.to_array()
  let mut start = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' {
      start = i + 1
    }
    i = i + 1
  }
  let buf = StringBuilder()
  while start < chars.length() {
    buf.write_char(chars[start])
    start = start + 1
  }
  buf.to_string()
}
