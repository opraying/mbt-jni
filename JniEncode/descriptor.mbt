///|
/// One JVM type descriptor (`I`, `Ljava/lang/String;`, `[B`, …).
#derive(Eq)
pub enum JType {
  Boolean
  Byte
  Char
  Short
  Int
  Long
  Float
  Double
  Void
  Object(String)
  Array(JType)
}

///|
pub extend JType with Eq::{equal, not_equal}

///|
/// Method descriptor `(args)return`.
#derive(Eq)
pub struct MethodDesc {
  args : Array[JType]
  ret : JType
}

///|
pub extend MethodDesc with Eq::{equal, not_equal}

///|
pub fn JType::parse(s : String) -> Result[JType, String] {
  let chars = s.to_array()
  match parse_type(chars, 0) {
    Err(err) => Err(err)
    Ok((ty, pos)) =>
      if pos == chars.length() {
        Ok(ty)
      } else {
        Err("trailing descriptor")
      }
  }
}

///|
pub fn MethodDesc::parse(s : String) -> Result[MethodDesc, String] {
  let chars = s.to_array()
  if chars.length() == 0 || chars[0] != '(' {
    return Err("method descriptor must start with '('")
  }
  match parse_args(chars, 1, []) {
    Err(err) => Err(err)
    Ok((args, pos)) => {
      let ret_at = pos + 1
      match parse_type(chars, ret_at) {
        Err(err) => Err(err)
        Ok((ret, next)) =>
          if next == chars.length() {
            Ok({ args, ret, })
          } else {
            Err("trailing method descriptor")
          }
      }
    }
  }
}

///|
fn parse_args(
  chars : Array[Char],
  pos : Int32,
  acc : Array[JType],
) -> Result[(Array[JType], Int32), String] {
  if pos >= chars.length() {
    return Err("unclosed method descriptor")
  }
  if chars[pos] == ')' {
    Ok((acc, pos))
  } else {
    match parse_type(chars, pos) {
      Err(err) => Err(err)
      Ok((ty, next)) => {
        acc.push(ty)
        parse_args(chars, next, acc)
      }
    }
  }
}

///|
fn parse_type(
  chars : Array[Char],
  pos : Int32,
) -> Result[(JType, Int32), String] {
  if pos >= chars.length() {
    return Err("truncated descriptor")
  }
  match chars[pos] {
    'Z' => Ok((Boolean, pos + 1))
    'B' => Ok((Byte, pos + 1))
    'C' => Ok((Char, pos + 1))
    'S' => Ok((Short, pos + 1))
    'I' => Ok((Int, pos + 1))
    'J' => Ok((Long, pos + 1))
    'F' => Ok((Float, pos + 1))
    'D' => Ok((Double, pos + 1))
    'V' => Ok((Void, pos + 1))
    '[' =>
      match parse_type(chars, pos + 1) {
        Err(err) => Err(err)
        Ok((elem, next)) => Ok((Array(elem), next))
      }
    'L' => parse_object(chars, pos + 1)
    _ => Err("bad descriptor type")
  }
}

///|
fn parse_object(
  chars : Array[Char],
  pos : Int32,
) -> Result[(JType, Int32), String] {
  let mut i = pos
  while i < chars.length() && chars[i] != ';' {
    i = i + 1
  }
  if i >= chars.length() || i == pos {
    return Err("bad object descriptor")
  }
  let name = chars_to_string(chars, pos, i)
  Ok((Object(name), i + 1))
}

///|
fn chars_to_string(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut i = start
  while i < end {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}
