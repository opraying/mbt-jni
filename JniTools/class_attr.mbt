///|
/// Attributes we keep. Everything else is skipped by its length.
priv struct MemberAttrs {
  throws : Array[String]
  signature : String
  constant : FieldValue?
  ret_null : NullKind
  param_null : Array[NullKind]
  inners : Array[InnerClass]
  /// `Code` → `LocalVariableTable` entries live from pc 0: (slot, name).
  locals : Array[(Int32, String)]
}

///|
fn empty_attrs() -> MemberAttrs {
  {
    throws: [],
    signature: "",
    constant: None,
    ret_null: Unknown,
    param_null: [],
    inners: [],
    locals: [],
  }
}

///|
fn prefer_null(have : NullKind, next : NullKind) -> NullKind {
  if have is Nullable || next is Nullable {
    Nullable
  } else if have is NonNull || next is NonNull {
    NonNull
  } else {
    Unknown
  }
}

///|
fn null_from_desc(desc : String) -> NullKind {
  if desc == "Landroid/annotation/NonNull;" ||
    desc == "Landroidx/annotation/NonNull;" ||
    desc == "Landroidx/annotation/RecentlyNonNull;" ||
    desc == "Lorg/jetbrains/annotations/NotNull;" {
    NonNull
  } else if desc == "Landroid/annotation/Nullable;" ||
    desc == "Landroidx/annotation/Nullable;" ||
    desc == "Landroidx/annotation/RecentlyNullable;" ||
    desc == "Lorg/jetbrains/annotations/Nullable;" {
    Nullable
  } else {
    Unknown
  }
}

///|
fn read_attributes(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[MemberAttrs, String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let mut attrs = empty_attrs()
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_named_attr(bytes, pos, pool, attrs) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(next) => {
            attrs = next
            i = i + 1
          }
        }
      }
      if ok {
        Ok(attrs)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn read_named_attr(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
  attrs : MemberAttrs,
) -> Result[MemberAttrs, String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(name_idx) =>
      match read_u4(bytes, pos) {
        Err(err) => Err(err)
        Ok(len) => {
          let end = pos[0] + len
          match utf8_at(pool, name_idx) {
            Err(err) => Err(err)
            Ok(name) =>
              match fill_attr(bytes, pos, pool, attrs, name, end) {
                Err(err) => Err(err)
                Ok(next) =>
                  if pos[0] < end {
                    match skip_bytes(bytes, pos, end - pos[0]) {
                      Err(err) => Err(err)
                      Ok(_) => Ok(next)
                    }
                  } else if pos[0] > end {
                    Err("bad attribute length")
                  } else {
                    Ok(next)
                  }
              }
          }
        }
      }
  }
}

///|
fn fill_attr(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
  attrs : MemberAttrs,
  name : String,
  end : Int32,
) -> Result[MemberAttrs, String] {
  if name == "Exceptions" {
    match read_exception_list(bytes, pos, pool, end) {
      Err(err) => Err(err)
      Ok(throws) =>
        Ok({
          throws,
          signature: attrs.signature,
          constant: attrs.constant,
          ret_null: attrs.ret_null,
          param_null: attrs.param_null,
          inners: attrs.inners,
          locals: attrs.locals,
        })
    }
  } else if name == "Signature" {
    match read_u2(bytes, pos) {
      Err(err) => Err(err)
      Ok(idx) =>
        match utf8_at(pool, idx) {
          Err(err) => Err(err)
          Ok(text) =>
            Ok({
              throws: attrs.throws,
              signature: text,
              constant: attrs.constant,
              ret_null: attrs.ret_null,
              param_null: attrs.param_null,
              inners: attrs.inners,
              locals: attrs.locals,
            })
        }
    }
  } else if name == "ConstantValue" {
    match read_u2(bytes, pos) {
      Err(err) => Err(err)
      Ok(idx) =>
        match resolve_const(pool, idx) {
          Err(err) => Err(err)
          Ok(value) =>
            Ok({
              throws: attrs.throws,
              signature: attrs.signature,
              constant: Some(value),
              ret_null: attrs.ret_null,
              param_null: attrs.param_null,
              inners: attrs.inners,
              locals: attrs.locals,
            })
        }
    }
  } else if name == "RuntimeInvisibleAnnotations" {
    match read_annotation_list(bytes, pos, pool) {
      Err(err) => Err(err)
      Ok(kind) =>
        Ok({
          throws: attrs.throws,
          signature: attrs.signature,
          constant: attrs.constant,
          ret_null: prefer_null(attrs.ret_null, kind),
          param_null: attrs.param_null,
          inners: attrs.inners,
          locals: attrs.locals,
        })
    }
  } else if name == "RuntimeInvisibleParameterAnnotations" {
    match read_param_annotations(bytes, pos, pool) {
      Err(err) => Err(err)
      Ok(params) =>
        Ok({
          throws: attrs.throws,
          signature: attrs.signature,
          constant: attrs.constant,
          ret_null: attrs.ret_null,
          param_null: params,
          inners: attrs.inners,
          locals: attrs.locals,
        })
    }
  } else if name == "InnerClasses" {
    match read_inner_classes(bytes, pos, pool) {
      Err(err) => Err(err)
      Ok(inners) =>
        Ok({
          throws: attrs.throws,
          signature: attrs.signature,
          constant: attrs.constant,
          ret_null: attrs.ret_null,
          param_null: attrs.param_null,
          inners,
          locals: attrs.locals,
        })
    }
  } else if name == "Code" {
    match read_code_locals(bytes, pos, pool, end) {
      Err(err) => Err(err)
      Ok(locals) => Ok({ ..attrs, locals, })
    }
  } else {
    match skip_bytes(bytes, pos, end - pos[0]) {
      Err(err) => Err(err)
      Ok(_) => Ok(attrs)
    }
  }
}

///|
/// Parameter names from a method body's `LocalVariableTable` (kept in
/// library jars/aars, Java and Kotlin alike): the entries starting at pc 0.
/// Reads to `end` of the `Code` attribute; anything unexpected yields none.
fn read_code_locals(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
  end : Int32,
) -> Result[Array[(Int32, String)], String] {
  let out : Array[(Int32, String)] = []
  let u2 = fn(at : Int32) -> Int32 {
    if at + 1 < end {
      (bytes[at].to_int() << 8) | bytes[at + 1].to_int()
    } else {
      -1
    }
  }
  let u4 = fn(at : Int32) -> Int32 {
    if at + 3 < end {
      (bytes[at].to_int() << 24) |
      (bytes[at + 1].to_int() << 16) |
      (bytes[at + 2].to_int() << 8) |
      bytes[at + 3].to_int()
    } else {
      -1
    }
  }
  let mut at = pos[0] + 4 // max_stack, max_locals
  let code_len = u4(at)
  if code_len >= 0 {
    at = at + 4 + code_len
    let exc = u2(at)
    if exc >= 0 {
      at = at + 2 + exc * 8
      let n_attr = u2(at)
      at = at + 2
      let mut k = 0
      while n_attr > 0 && k < n_attr && at + 6 <= end {
        let name_idx = u2(at)
        let len = u4(at + 2)
        if len < 0 {
          break
        }
        let body = at + 6
        match utf8_at(pool, name_idx) {
          Ok("LocalVariableTable") => {
            let count = u2(body)
            for e in 0..<count {
              let base = body + 2 + e * 10
              if base + 10 <= end && u2(base) == 0 {
                match utf8_at(pool, u2(base + 4)) {
                  Ok(lname) => out.push((u2(base + 8), lname))
                  Err(_) => ()
                }
              }
            }
          }
          _ => ()
        }
        at = body + len
        k = k + 1
      }
    }
  }
  match skip_bytes(bytes, pos, end - pos[0]) {
    Err(err) => Err(err)
    Ok(_) => Ok(out)
  }
}

///|
fn read_exception_list(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
  end : Int32,
) -> Result[Array[String], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let throws : Array[String] = []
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
                throws.push(name)
                i = i + 1
              }
            }
        }
      }
      if ok && pos[0] > end {
        ok = false
        err = "bad Exceptions attribute"
      }
      if ok {
        Ok(throws)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn read_inner_classes(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Array[InnerClass], String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let rows : Array[InnerClass] = []
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_u2(bytes, pos) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(inner_idx) =>
            match read_u2(bytes, pos) {
              Err(e) => {
                ok = false
                err = e
              }
              Ok(outer_idx) =>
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
                      Ok(access) =>
                        match class_name(pool, inner_idx) {
                          Err(e) => {
                            ok = false
                            err = e
                          }
                          Ok(inner) =>
                            match class_name(pool, outer_idx) {
                              Err(e) => {
                                ok = false
                                err = e
                              }
                              Ok(outer) =>
                                match utf8_or_empty(pool, name_idx) {
                                  Err(e) => {
                                    ok = false
                                    err = e
                                  }
                                  Ok(simple) => {
                                    rows.push({ inner, outer, simple, access, })
                                    i = i + 1
                                  }
                                }
                            }
                        }
                    }
                }
            }
        }
      }
      if ok {
        Ok(rows)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn utf8_or_empty(pool : Array[CpInfo], index : Int32) -> Result[String, String] {
  if index == 0 {
    Ok("")
  } else {
    utf8_at(pool, index)
  }
}

///|
fn read_annotation_list(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[NullKind, String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let mut kind : NullKind = Unknown
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_one_annotation(bytes, pos, pool) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(next) => {
            kind = prefer_null(kind, next)
            i = i + 1
          }
        }
      }
      if ok {
        Ok(kind)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn read_param_annotations(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Array[NullKind], String] {
  match read_u1(bytes, pos) {
    Err(err) => Err(err)
    Ok(n) => {
      let params : Array[NullKind] = []
      let mut i = 0
      let mut ok = true
      let mut err = ""
      while i < n && ok {
        match read_annotation_list(bytes, pos, pool) {
          Err(e) => {
            ok = false
            err = e
          }
          Ok(kind) => {
            params.push(kind)
            i = i + 1
          }
        }
      }
      if ok {
        Ok(params)
      } else {
        Err(err)
      }
    }
  }
}

///|
fn read_one_annotation(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[NullKind, String] {
  match read_u2(bytes, pos) {
    Err(err) => Err(err)
    Ok(type_idx) =>
      match utf8_at(pool, type_idx) {
        Err(err) => Err(err)
        Ok(desc) =>
          match read_u2(bytes, pos) {
            Err(err) => Err(err)
            Ok(pairs) => {
              let kind = null_from_desc(desc)
              let mut i = 0
              let mut ok = true
              let mut err = ""
              while i < pairs && ok {
                match read_u2(bytes, pos) {
                  Err(e) => {
                    ok = false
                    err = e
                  }
                  Ok(_) =>
                    match skip_element_value(bytes, pos, pool) {
                      Err(e) => {
                        ok = false
                        err = e
                      }
                      Ok(_) => i = i + 1
                    }
                }
              }
              if ok {
                Ok(kind)
              } else {
                Err(err)
              }
            }
          }
      }
  }
}

///|
fn skip_element_value(
  bytes : Bytes,
  pos : Array[Int32],
  pool : Array[CpInfo],
) -> Result[Unit, String] {
  match read_u1(bytes, pos) {
    Err(err) => Err(err)
    Ok(tag) =>
      if tag == 64 {
        match read_one_annotation(bytes, pos, pool) {
          Err(err) => Err(err)
          Ok(_) => Ok(())
        }
      } else if tag == 91 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(n) => {
            let mut i = 0
            let mut ok = true
            let mut err = ""
            while i < n && ok {
              match skip_element_value(bytes, pos, pool) {
                Err(e) => {
                  ok = false
                  err = e
                }
                Ok(_) => i = i + 1
              }
            }
            if ok {
              Ok(())
            } else {
              Err(err)
            }
          }
        }
      } else if tag == 101 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(_) =>
            match read_u2(bytes, pos) {
              Err(err) => Err(err)
              Ok(_) => Ok(())
            }
        }
      } else if tag == 66 ||
        tag == 67 ||
        tag == 68 ||
        tag == 70 ||
        tag == 73 ||
        tag == 74 ||
        tag == 83 ||
        tag == 90 ||
        tag == 99 ||
        tag == 115 {
        match read_u2(bytes, pos) {
          Err(err) => Err(err)
          Ok(_) => Ok(())
        }
      } else {
        Err("bad annotation value")
      }
  }
}
