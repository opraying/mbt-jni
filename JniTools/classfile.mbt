///|
/// One method from a Java class file. `throws` is the Exceptions
/// attribute only (internal names). Absent attribute means empty.
/// Checked versus runtime is left to the caller.
pub struct ClassMethod {
  name : String
  descriptor : String
  access : Int32
  is_static : Bool
  is_public : Bool
  throws : Array[String]
  signature : String
  ret_null : NullKind
  param_null : Array[NullKind]
  /// From the `LocalVariableTable`; `""` where unknown (abstract methods).
  param_names : Array[String]
}

///|
/// A class file, parsed far enough to name `this`, its parents, fields, and methods.
pub struct ClassFile {
  this_class : String
  super_class : String
  access : Int32
  interfaces : Array[String]
  signature : String
  fields : Array[ClassField]
  methods : Array[ClassMethod]
  inners : Array[InnerClass]
}

///|
/// One row of the InnerClasses attribute. `simple` is empty for an anonymous class.
pub struct InnerClass {
  inner : String
  outer : String
  simple : String
  access : Int32
}

///|
/// One field. `constant` is set only when a ConstantValue attribute is present.
pub struct ClassField {
  name : String
  descriptor : String
  access : Int32
  is_static : Bool
  is_public : Bool
  is_final : Bool
  constant : FieldValue?
  signature : String
  null_kind : NullKind
}

///|
/// A ConstantValue. Float and double keep their IEEE bits.
pub enum FieldValue {
  Int(Int32)
  Long(Int64)
  FloatBits(Int32)
  DoubleBits(Int64)
  Str(String)
}

///|
/// Constant-pool entry we may need later. Other tags are `Skip`.
/// Long and Double also push a following `Skip` hole.
priv enum CpInfo {
  Utf8(String)
  ClassIdx(Int32)
  IntBits(Int32)
  FloatBits(Int32)
  LongBits(Int64)
  DoubleBits(Int64)
  StringIdx(Int32)
  Skip
}

///|
/// `checked` is already filtered (`checked_throws` / `is_checked_exception`).
/// `is_ctor` follows the JVM name `<init>`, not a flag.
pub fn ClassMethod::to_method_ir(
  self : ClassMethod,
  owner : String,
  checked : Array[String],
) -> MethodIr {
  {
    owner,
    name: self.name,
    descriptor: self.descriptor,
    is_ctor: self.name == "<init>",
    is_static: self.is_static,
    checked_throws: checked,
  }
}

///|
/// Parse one class file. Stops with `Err` on a short buffer, bad magic,
/// or an unknown constant-pool tag. Unknown attributes are skipped by length.
pub fn ClassFile::parse(bytes : Bytes) -> Result[ClassFile, String] {
  match read_header(bytes) {
    Err(err) => Err(err)
    Ok(pos) =>
      match read_pool(bytes, pos) {
        Err(err) => Err(err)
        Ok(pool) => read_body(bytes, pos, pool)
      }
  }
}

///|
fn read_header(bytes : Bytes) -> Result[Array[Int32], String] {
  if bytes.length() < 8 {
    return Err("truncated class file")
  }
  let b0 = bytes[0].to_int()
  let b1 = bytes[1].to_int()
  let b2 = bytes[2].to_int()
  let b3 = bytes[3].to_int()
  // CA FE BA BE
  if !(b0 == 202 && b1 == 254 && b2 == 186 && b3 == 190) {
    return Err("bad magic")
  }
  let pos = [4]
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(_) =>
      match read_u2(bytes, pos) {
        Err(err) => Err(err)
        Ok(_) => Ok(pos)
      }
  }
}

///|
fn read_body(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[ClassFile, String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(flags) =>
      match read_u2(bytes, pos) {
        Err(err) => Err(err)
        Ok(this_idx) =>
          match class_name(pool, this_idx) {
            Err(err) => Err(err)
            Ok(this_class) =>
              match read_u2(bytes, pos) {
                Err(err) => Err(err)
                Ok(super_idx) =>
                  match class_name(pool, super_idx) {
                    Err(err) => Err(err)
                    Ok(super_class) =>
                      match read_interfaces(bytes, pos, pool) {
                        Err(err) => Err(err)
                        Ok(interfaces) =>
                          match read_fields(bytes, pos, pool) {
                            Err(err) => Err(err)
                            Ok(fields) =>
                              match read_methods(bytes, pos, pool) {
                                Err(err) => Err(err)
                                Ok(methods) =>
                                  match read_attributes(bytes, pos, pool) {
                                    Err(err) => Err(err)
                                    Ok(attrs) =>
                                      Ok({
                                        this_class,
                                        super_class,
                                        access: flags,
                                        interfaces,
                                        signature: attrs.signature,
                                        fields,
                                        methods,
                                        inners: attrs.inners,
                                      })
                                  }
                              }
                          }
                      }
                  }
              }
          }
      }
  }
}

///|
fn read_u1(bytes : Bytes, pos : Array[Int32]) -> Result[Int32, String] {
  let p = pos[0]
  if p < 0 || p + 1 > bytes.length() {
    Err("truncated class file")
  } else {
    pos[0] = p + 1
    Ok(bytes[p].to_int())
  }
}

///|
fn read_u2(bytes : Bytes, pos : Array[Int32]) -> Result[Int32, String] {
  let p = pos[0]
  if p < 0 || p + 2 > bytes.length() {
    Err("truncated class file")
  } else {
    let v = (bytes[p].to_int() << 8) | bytes[p + 1].to_int()
    pos[0] = p + 2
    Ok(v)
  }
}

///|
/// Big-endian u4 that must fit in a non-negative `Int` (attribute lengths).
fn read_u4(bytes : Bytes, pos : Array[Int32]) -> Result[Int32, String] {
  let p = pos[0]
  if p < 0 || p + 4 > bytes.length() {
    Err("truncated class file")
  } else {
    let b0 = bytes[p].to_int()
    let b1 = bytes[p + 1].to_int()
    let b2 = bytes[p + 2].to_int()
    let b3 = bytes[p + 3].to_int()
    if b0 >= 128 {
      Err("attribute too large")
    } else {
      pos[0] = p + 4
      Ok((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
    }
  }
}

///|
/// Big-endian i32, including the sign bit. `read_u4` rejects that bit.
fn read_i32(bytes : Bytes, pos : Array[Int32]) -> Result[Int32, String] {
  let p = pos[0]
  if p < 0 || p + 4 > bytes.length() {
    Err("truncated class file")
  } else {
    let mut wide = 0L
    let mut i = 0
    while i < 4 {
      wide = (wide << 8) | bytes[p + i].to_int().to_int64()
      i = i + 1
    }
    pos[0] = p + 4
    Ok(wide.to_int())
  }
}

///|
fn read_i64(bytes : Bytes, pos : Array[Int32]) -> Result[Int64, String] {
  let p = pos[0]
  if p < 0 || p + 8 > bytes.length() {
    Err("truncated class file")
  } else {
    let mut wide = 0L
    let mut i = 0
    while i < 8 {
      wide = (wide << 8) | bytes[p + i].to_int().to_int64()
      i = i + 1
    }
    pos[0] = p + 8
    Ok(wide)
  }
}

///|
fn skip_bytes(
  bytes : Bytes,
  pos : Array[Int32],
  n : Int32,
) -> Result[Unit, String] {
  if n < 0 {
    return Err("bad length")
  }
  let p = pos[0]
  if p < 0 || p + n > bytes.length() {
    Err("truncated class file")
  } else {
    pos[0] = p + n
    Ok(())
  }
}

///|
fn read_pool(
  bytes : Bytes,
  pos : Array[Int32],
) -> Result[Array[CpInfo], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(count) => {
      if count <= 0 {
        return Err("bad constant pool count")
      }
      let pool : Array[CpInfo] = [Skip]
      let mut i = 1
      let mut ok = true
      let mut err = ""
      while i < count && ok {
        match read_cp_entry(bytes, pos) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok((info, wide)) => {
            pool.push(info)
            if wide {
              if i + 1 >= count {
                ok = false
                err = "bad constant pool"
              } else {
                pool.push(Skip)
                i = i + 2
              }
            } else {
              i = i + 1
            }
          }
        }
      }
      if ok && (i != count || pool.length() != count) {
        ok = false
        err = "bad constant pool"
      }
      if ok {
        Ok(pool)
      } else {
        Err(err)
      }
    }
  }
}

///|
/// Tags 1, 3–12, 15–20. Tag 2 (historical Unicode) is rejected.
/// The `Bool` is true when the entry occupies two pool slots.
fn read_cp_entry(
  bytes : Bytes,
  pos : Array[Int32],
) -> Result[(CpInfo, Bool), String] {
  match read_u1(bytes, pos) {
    Err(err) => Err(err)
    Ok(tag) =>
      if tag == 1 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(len) => {
            let start = pos[0]
            match skip_bytes(bytes, pos, len) {
              Err(err) => Err(err)
              Ok(_) =>
                match decode_mutf8(bytes, start, len) {
                  Err(err) => Err(err)
                  Ok(text) => Ok((Utf8(text), false))
                }
            }
          }
        }
      } else if tag == 7 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(name_idx) => Ok((ClassIdx(name_idx), false))
        }
      } else if tag == 3 {
        match read_i32(bytes, pos) {
          Err(err) => Err(err)
          Ok(bits) => Ok((IntBits(bits), false))
        }
      } else if tag == 4 {
        match read_i32(bytes, pos) {
          Err(err) => Err(err)
          Ok(bits) => Ok((FloatBits(bits), false))
        }
      } else if tag == 5 {
        match read_i64(bytes, pos) {
          Err(err) => Err(err)
          Ok(bits) => Ok((LongBits(bits), true))
        }
      } else if tag == 6 {
        match read_i64(bytes, pos) {
          Err(err) => Err(err)
          Ok(bits) => Ok((DoubleBits(bits), true))
        }
      } else if tag == 8 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(idx) => Ok((StringIdx(idx), false))
        }
      } else if tag == 16 || tag == 19 || tag == 20 {
        skip_entry(bytes, pos, 2, false)
      } else if tag == 9 ||
        tag == 10 ||
        tag == 11 ||
        tag == 12 ||
        tag == 17 ||
        tag == 18 {
        skip_entry(bytes, pos, 4, false)
      } else if tag == 15 {
        skip_entry(bytes, pos, 3, false)
      } else {
        Err("unknown constant pool tag " + tag.to_string())
      }
  }
}

///|
fn skip_entry(
  bytes : Bytes,
  pos : Array[Int32],
  n : Int32,
  wide : Bool,
) -> Result[(CpInfo, Bool), String] {
  match skip_bytes(bytes, pos, n) {
    Err(err) => Err(err)
    Ok(_) => Ok((Skip, wide))
  }
}

///|
fn push_cp(buf : StringBuilder, cp : Int32) -> Bool {
  match cp.to_char() {
    Some(ch) => {
      buf.write_char(ch)
      true
    }
    None => false
  }
}

///|
/// JVM modified UTF-8. ASCII is the common path for names and descriptors.
fn decode_mutf8(
  bytes : Bytes,
  start : Int32,
  len : Int32,
) -> Result[String, String] {
  if start < 0 || len < 0 || start + len > bytes.length() {
    return Err("truncated class file")
  }
  let end = start + len
  let buf = StringBuilder()
  let mut i = start
  let mut ok = true
  let mut err = ""
  while i < end && ok {
    let b = bytes[i].to_int()
    if b <= 127 {
      if !push_cp(buf, b) {
        ok = false
        err = "bad modified utf8"
      }
      i = i + 1
    } else if (b & 0xE0) == 0xC0 {
      if i + 2 > end {
        ok = false
        err = "bad modified utf8"
      } else {
        let b2 = bytes[i + 1].to_int()
        if (b2 & 0xC0) != 0x80 {
          ok = false
          err = "bad modified utf8"
        } else {
          let cp = ((b & 0x1F) << 6) | (b2 & 0x3F)
          if !push_cp(buf, cp) {
            ok = false
            err = "bad modified utf8"
          }
          i = i + 2
        }
      }
    } else if (b & 0xF0) == 0xE0 {
      if i + 3 > end {
        ok = false
        err = "bad modified utf8"
      } else {
        let b2 = bytes[i + 1].to_int()
        let b3 = bytes[i + 2].to_int()
        if (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
          ok = false
          err = "bad modified utf8"
        } else {
          let cp = ((b & 0x0F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F)
          if cp >= 0xD800 && cp <= 0xDBFF {
            if i + 6 > end {
              ok = false
              err = "bad modified utf8"
            } else {
              let c0 = bytes[i + 3].to_int()
              let c1 = bytes[i + 4].to_int()
              let c2 = bytes[i + 5].to_int()
              if (c0 & 0xF0) != 0xE0 ||
                (c1 & 0xC0) != 0x80 ||
                (c2 & 0xC0) != 0x80 {
                ok = false
                err = "bad modified utf8"
              } else {
                let lo = ((c0 & 0x0F) << 12) | ((c1 & 0x3F) << 6) | (c2 & 0x3F)
                if lo < 0xDC00 || lo > 0xDFFF {
                  ok = false
                  err = "bad modified utf8"
                } else {
                  let u = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                  if !push_cp(buf, u) {
                    ok = false
                    err = "bad modified utf8"
                  }
                  i = i + 6
                }
              }
            }
          } else {
            if !push_cp(buf, cp) {
              ok = false
              err = "bad modified utf8"
            }
            i = i + 3
          }
        }
      }
    } else {
      ok = false
      err = "bad modified utf8"
    }
  }
  if ok {
    Ok(buf.to_string())
  } else {
    Err(err)
  }
}

///|
fn utf8_at(pool : Array[CpInfo], index : Int32) -> Result[String, String] {
  if index <= 0 || index >= pool.length() {
    return Err("bad constant pool index")
  }
  match pool[index] {
    Utf8(text) => Ok(text)
    _ => Err("expected utf8")
  }
}

///|
fn class_name(pool : Array[CpInfo], index : Int32) -> Result[String, String] {
  if index == 0 {
    return Ok("")
  }
  if index < 0 || index >= pool.length() {
    return Err("bad constant pool index")
  }
  match pool[index] {
    ClassIdx(name_idx) => utf8_at(pool, name_idx)
    _ => Err("expected class")
  }
}

///|
fn read_interfaces(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Array[String], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let ifaces : Array[String] = []
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_u2(bytes, pos) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(idx) =>
            match class_name(pool, idx) {
              Err(e) => {
                ok = false
                err = e
              }
              Ok(name) => {
                ifaces.push(name)
                i = i + 1
              }
            }
        }
      }
      if ok {
        Ok(ifaces)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn read_fields(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Array[ClassField], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let fields : Array[ClassField] = []
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_u2(bytes, pos) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(flags) =>
            match read_u2(bytes, pos) {
              Err(e) => {
                ok = false
                err = e
              }
              Ok(name_idx) =>
                match read_u2(bytes, pos) {
                  Err(e) => {
                    ok = false
                    err = e
                  }
                  Ok(desc_idx) =>
                    match utf8_at(pool, name_idx) {
                      Err(e) => {
                        ok = false
                        err = e
                      }
                      Ok(name) =>
                        match utf8_at(pool, desc_idx) {
                          Err(e) => {
                            ok = false
                            err = e
                          }
                          Ok(desc) =>
                            match read_attributes(bytes, pos, pool) {
                              Err(e) => {
                                ok = false
                                err = e
                              }
                              Ok(attrs) => {
                                fields.push({
                                  name,
                                  descriptor: desc,
                                  access: flags,
                                  is_static: (flags & 0x0008) != 0,
                                  is_public: (flags & 0x0001) != 0,
                                  is_final: (flags & 0x0010) != 0,
                                  constant: attrs.constant,
                                  signature: attrs.signature,
                                  null_kind: attrs.ret_null,
                                })
                                i = i + 1
                              }
                            }
                        }
                    }
                }
            }
        }
      }
      if ok {
        Ok(fields)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn resolve_const(
  pool : Array[CpInfo],
  index : Int32,
) -> Result[FieldValue, String] {
  if index <= 0 || index >= pool.length() {
    return Err("bad constant value")
  }
  match pool[index] {
    IntBits(value) => Ok(Int(value))
    LongBits(value) => Ok(Long(value))
    FloatBits(value) => Ok(FloatBits(value))
    DoubleBits(value) => Ok(DoubleBits(value))
    StringIdx(idx) =>
      match utf8_at(pool, idx) {
        Err(err) => Err(err)
        Ok(text) => Ok(Str(text))
      }
    _ => Err("bad constant value")
  }
}

///|
fn read_methods(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Array[ClassMethod], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let methods : Array[ClassMethod] = []
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_u2(bytes, pos) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(flags) =>
            match read_u2(bytes, pos) {
              Err(e) => {
                ok = false
                err = e
              }
              Ok(name_idx) =>
                match read_u2(bytes, pos) {
                  Err(e) => {
                    ok = false
                    err = e
                  }
                  Ok(desc_idx) =>
                    match read_attributes(bytes, pos, pool) {
                      Err(e) => {
                        ok = false
                        err = e
                      }
                      Ok(attrs) =>
                        match utf8_at(pool, name_idx) {
                          Err(e) => {
                            ok = false
                            err = e
                          }
                          Ok(name) =>
                            match utf8_at(pool, desc_idx) {
                              Err(e) => {
                                ok = false
                                err = e
                              }
                              Ok(desc) => {
                                methods.push({
                                  name,
                                  descriptor: desc,
                                  access: flags,
                                  is_static: (flags & 0x0008) != 0,
                                  is_public: (flags & 0x0001) != 0,
                                  throws: attrs.throws,
                                  signature: attrs.signature,
                                  ret_null: attrs.ret_null,
                                  param_null: attrs.param_null,
                                  param_names: names_from_locals(
                                    desc,
                                    (flags & 0x0008) != 0,
                                    attrs.locals,
                                  ),
                                })
                                i = i + 1
                              }
                            }
                        }
                    }
                }
            }
        }
      }
      if ok {
        Ok(methods)
      } else {
        Err(err)
      }
    }
  }
}

///|
/// Map `LocalVariableTable` slots onto descriptor arguments (`this` in
/// slot 0 for instance methods, `long`/`double` take two slots). Kotlin
/// receivers (`$this$foo`) become `receiver`; other `$` names are dropped.
fn is_plain_ident(name : String) -> Bool {
  if name == "" {
    return false
  }
  for i, c in name.to_array() {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      c == '_' ||
      (i > 0 && c >= '0' && c <= '9')
    if !ok {
      return false
    }
  }
  true
}

///|
fn names_from_locals(
  descriptor : String,
  is_static : Bool,
  locals : Array[(Int32, String)],
) -> Array[String] {
  if locals.length() == 0 {
    return []
  }
  let chars = descriptor.to_array()
  let out : Array[String] = []
  let mut slot = if is_static { 0 } else { 1 }
  let mut i = 1
  while i < chars.length() && chars[i] != ')' {
    let wide = chars[i] == 'J' || chars[i] == 'D'
    while i < chars.length() && chars[i] == '[' {
      i = i + 1
    }
    if i < chars.length() && chars[i] == 'L' {
      while i < chars.length() && chars[i] != ';' {
        i = i + 1
      }
    }
    i = i + 1
    let mut name = ""
    for l in locals {
      if l.0 == slot {
        name = l.1
      }
    }
    if name.has_prefix("$this") {
      name = "receiver"
    } else if !is_plain_ident(name) || name == "this" {
      // Kotlin's `<set-?>`, `$i$a$...` and other compiler names.
      name = ""
    }
    out.push(name)
    slot = slot + (if wide { 2 } else { 1 })
  }
  out
}
