///|
/// Emit one wrapper. `None` only when the descriptor does not parse or
/// contains a slot we cannot put in `Args`.
pub fn emit_method(meth : MethodIr) -> String? {
  match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Err(_) => None
    Ok(desc) =>
      match invoke_name(desc, meth.is_ctor, meth.is_static) {
        None => None
        Some(invoke) => Some(emit_body(meth, desc, invoke))
      }
  }
}

///|
fn emit_body(
  meth : MethodIr,
  desc : @JniEncode.MethodDesc,
  invoke : String,
) -> String {
  let buf = StringBuilder()
  let ty = type_name(meth.owner)
  let cell = cell_name(meth)
  let mname = if meth.is_ctor { "<init>" } else { meth.name }
  let static_flag = if meth.is_static { "true" } else { "false" }
  buf.write_string(
    "let " +
    cell +
    " : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b\"" +
    meth.owner +
    "\", b\"" +
    mname +
    "\", b\"" +
    meth.descriptor +
    "\", " +
    static_flag +
    ")\n",
  )
  buf.write_string(
    "pub fn " +
    ty +
    "::" +
    fn_name(meth) +
    "(" +
    params(meth, desc, ty) +
    ") -> " +
    ret_ty(meth, desc, ty) +
    " {\n",
  )
  let n = desc.args.length()
  let direct : String? = if n == 0 {
    Some(fast_invoke_0(desc.ret, meth.is_ctor, meth.is_static, false))
  } else if n == 1 {
    fast_invoke_1(desc.ret, desc.args[0], meth.is_ctor, meth.is_static, false)
  } else {
    None
  }
  match direct {
    Some(fast_call) =>
      write_fast_invoke(buf, meth, desc, fast_call, ty, cell, n)
    None => {
      write_args(buf, desc, cell)
      write_invoke(buf, meth, desc, invoke, ty, cell)
    }
  }
  buf.write_string("}\n")
  buf.to_string()
}

///|
fn write_fast_invoke(
  buf : StringBuilder,
  meth : MethodIr,
  desc : @JniEncode.MethodDesc,
  fast_call : String,
  ty : String,
  cell : String,
  n : Int32,
) -> Unit {
  let arg_list = if n == 0 {
    if meth.is_ctor || meth.is_static {
      "()"
    } else {
      "(self.0)"
    }
  } else if meth.is_ctor || meth.is_static {
    "(arg0)"
  } else {
    "(self.0, arg0)"
  }
  if meth.is_ctor {
    buf.write_string("  let made = " + cell + "." + fast_call + arg_list + "\n")
    if must_raise(meth) {
      buf.write_string("  match made {\n")
      buf.write_string("    Some(obj) => " + ty + "(obj)\n")
      buf.write_string("    None => { @JniRuntime.check_jni()\n")
      buf.write_string("      raise @JniRuntime.Missing }\n")
      buf.write_string("  }\n")
    } else {
      buf.write_string("  match made {\n")
      buf.write_string("    None => None\n")
      buf.write_string("    Some(obj) => Some(" + ty + "(obj))\n")
      buf.write_string("  }\n")
    }
  } else if must_raise(meth) && !(desc.ret is Void) {
    buf.write_string(
      "  let value = " + cell + "." + fast_call + arg_list + "\n",
    )
    buf.write_string("  @JniRuntime.check_jni()\n")
    buf.write_string("  value\n")
  } else {
    buf.write_string("  " + cell + "." + fast_call + arg_list + "\n")
    if must_raise(meth) {
      buf.write_string("  @JniRuntime.check_jni()\n")
    }
  }
}

///|
fn cell_name(meth : MethodIr) -> String {
  "m_" + snake(type_name(meth.owner)) + "_" + snake(fn_name(meth))
}

///|
fn write_invoke(
  buf : StringBuilder,
  meth : MethodIr,
  desc : @JniEncode.MethodDesc,
  invoke : String,
  ty : String,
  cell : String,
) -> Unit {
  let release = if desc.args.length() == 0 {
    ""
  } else {
    "  " + cell + ".release_args()\n"
  }
  if meth.is_ctor {
    buf.write_string("  let made = " + cell + ".invoke_new(args)\n")
    buf.write_string(release)
    if must_raise(meth) {
      buf.write_string("  match made {\n")
      buf.write_string("    Some(obj) => " + ty + "(obj)\n")
      buf.write_string("    None => { @JniRuntime.check_jni()\n")
      buf.write_string("      raise @JniRuntime.Missing }\n")
      buf.write_string("  }\n")
    } else {
      buf.write_string("  match made {\n")
      buf.write_string("    None => None\n")
      buf.write_string("    Some(obj) => Some(" + ty + "(obj))\n")
      buf.write_string("  }\n")
    }
  } else if must_raise(meth) && !(desc.ret is Void) {
    let recv = if meth.is_static { "(args)" } else { "(self.0, args)" }
    buf.write_string("  let value = " + cell + "." + invoke + recv + "\n")
    buf.write_string(release)
    buf.write_string("  @JniRuntime.check_jni()\n")
    buf.write_string("  value\n")
  } else if meth.is_static {
    buf.write_string("  " + cell + "." + invoke + "(args)\n")
    buf.write_string(release)
    if must_raise(meth) {
      buf.write_string("  @JniRuntime.check_jni()\n")
    }
  } else {
    buf.write_string("  " + cell + "." + invoke + "(self.0, args)\n")
    buf.write_string(release)
    if must_raise(meth) {
      buf.write_string("  @JniRuntime.check_jni()\n")
    }
  }
}

///|
fn must_raise(meth : MethodIr) -> Bool {
  meth.checked_throws.length() > 0
}

///|
fn write_args(
  buf : StringBuilder,
  desc : @JniEncode.MethodDesc,
  cell : String,
) -> Unit {
  let n = desc.args.length()
  if n == 0 {
    buf.write_string("  let args = @JniRuntime.Args::make(0)\n")
  } else {
    buf.write_string(
      "  let args = " + cell + ".borrow_args(" + n.to_string() + ")\n",
    )
  }
  let mut i = 0
  while i < desc.args.length() {
    let setter = match setter_name(desc.args[i]) {
      Some(name) => name
      None => "set_i32"
    }
    buf.write_string(
      "  args." + setter + "(" + i.to_string() + ", arg" + i.to_string() + ")\n",
    )
    i = i + 1
  }
}

///|
fn params(meth : MethodIr, desc : @JniEncode.MethodDesc, ty : String) -> String {
  let buf = StringBuilder()
  let mut need_comma = false
  if !(meth.is_ctor || meth.is_static) {
    buf.write_string("self : " + ty)
    need_comma = true
  }
  let mut i = 0
  while i < desc.args.length() {
    if need_comma {
      buf.write_string(", ")
    }
    buf.write_string("arg" + i.to_string() + " : " + arg_ty(desc.args[i]))
    need_comma = true
    i = i + 1
  }
  buf.to_string()
}

///|
fn ret_ty(meth : MethodIr, desc : @JniEncode.MethodDesc, ty : String) -> String {
  let base = if meth.is_ctor {
    if must_raise(meth) {
      ty
    } else {
      ty + "?"
    }
  } else {
    match desc.ret {
      Void => "Unit"
      Object(_) | Array(_) => "@JniRuntime.JObject?"
      Boolean => "Bool"
      Byte => "Byte"
      Char => "UInt16"
      Short => "Int16"
      Int => "Int"
      Long => "Int64"
      Float => "Float"
      Double => "Double"
    }
  }
  if must_raise(meth) {
    base + " raise @JniRuntime.JniError"
  } else {
    base
  }
}

///|
fn arg_ty(ty : @JniEncode.JType) -> String {
  match ty {
    Object(_) | Array(_) => "@JniRuntime.JObject"
    Boolean => "Bool"
    Byte => "Byte"
    Char => "UInt16"
    Short => "Int16"
    Int => "Int"
    Long => "Int64"
    Float => "Float"
    Double => "Double"
    Void => "Unit"
  }
}

///|
fn fn_name(meth : MethodIr) -> String {
  if meth.is_ctor {
    "new"
  } else {
    snake(meth.name)
  }
}

///|
fn type_name(owner : String) -> String {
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

///|
fn snake(name : String) -> String {
  let chars = name.to_array()
  let buf = StringBuilder()
  let mut i = 0
  let mut prev_us = true
  while i < chars.length() {
    let c = chars[i]
    if c == '/' || c == '.' || c == '_' || c == '$' {
      if !prev_us {
        buf.write_char('_')
        prev_us = true
      }
    } else if c >= 'A' && c <= 'Z' {
      let prev_lower = i > 0 && chars[i - 1] >= 'a' && chars[i - 1] <= 'z'
      let next_lower = i + 1 < chars.length() &&
        chars[i + 1] >= 'a' &&
        chars[i + 1] <= 'z'
      let prev_upper = i > 0 && chars[i - 1] >= 'A' && chars[i - 1] <= 'Z'
      if !prev_us && (prev_lower || (prev_upper && next_lower)) {
        buf.write_char('_')
      }
      match (c.to_int() + 32).to_char() {
        Some(lower) => buf.write_char(lower)
        None => buf.write_char(c)
      }
      prev_us = false
    } else {
      buf.write_char(c)
      prev_us = false
    }
    i = i + 1
  }
  buf.to_string()
}
