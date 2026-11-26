///|
/// A zip archive. `raw` is the C handle. Callers that still need entries
/// must not drop the value that owns it; there is no finalizer.
pub struct Jar {
  raw : Int64
}

///|
#borrow(data)
extern "C" fn jni_jar_open_bytes(data : Bytes) -> Int64 = "jni_jar_open_bytes"

///|
#borrow(path)
extern "C" fn jni_jar_open(path : String) -> Int64 = "jni_jar_open"

///|
extern "C" fn jni_jar_count(jar : Int64) -> Int32 = "jni_jar_count"

///|
extern "C" fn jni_jar_name(jar : Int64, index : Int32) -> String = "jni_jar_name"

///|
extern "C" fn jni_jar_bytes(jar : Int64, index : Int32) -> Bytes = "jni_jar_bytes"

///|
extern "C" fn jni_jar_close(jar : Int64) -> Unit = "jni_jar_close"

///|
#borrow(data)
extern "C" fn jni_deflate_raw(data : Bytes) -> Bytes = "jni_deflate_raw"

///|
pub fn Jar::open_path(path : String) -> Jar? {
  let raw = jni_jar_open(path)
  if raw == 0L {
    None
  } else {
    Some({ raw, })
  }
}

///|
pub fn Jar::open_bytes(data : Bytes) -> Jar? {
  let raw = jni_jar_open_bytes(data)
  if raw == 0L {
    None
  } else {
    Some({ raw, })
  }
}

///|
pub fn Jar::count(self : Jar) -> Int32 {
  jni_jar_count(self.raw)
}

///|
pub fn Jar::name_at(self : Jar, index : Int32) -> String {
  jni_jar_name(self.raw, index)
}

///|
pub fn Jar::bytes_at(self : Jar, index : Int32) -> Bytes {
  jni_jar_bytes(self.raw, index)
}

///|
pub fn Jar::close(self : Jar) -> Unit {
  jni_jar_close(self.raw)
}

///|
pub fn Jar::find(self : Jar, name : String) -> Bytes? {
  let mut i = 0
  let n = self.count()
  while i < n {
    if self.name_at(i) == name {
      let data = self.bytes_at(i)
      if data.length() == 0 {
        return None
      }
      return Some(data)
    }
    i = i + 1
  }
  None
}

///|
/// An `.aar` is a zip whose `classes.jar` is itself a jar.
pub fn Jar::nested(self : Jar, name : String) -> Jar? {
  match self.find(name) {
    None => None
    Some(data) => Jar::open_bytes(data)
  }
}

///|
priv struct ZipItem {
  name : String
  meth : Int32
  payload : Bytes
  uncomp : Int32
}

///|
fn push_u16le(buf : Array[Int32], value : Int32) -> Unit {
  buf.push(value & 255)
  buf.push((value >> 8) & 255)
}

///|
fn push_u32le(buf : Array[Int32], value : Int32) -> Unit {
  buf.push(value & 255)
  buf.push((value >> 8) & 255)
  buf.push((value >> 16) & 255)
  buf.push((value >> 24) & 255)
}

///|
fn push_ascii(buf : Array[Int32], text : String) -> Unit {
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() {
    buf.push(chars[i].to_int())
    i = i + 1
  }
}

///|
fn zip_bytes(items : Array[ZipItem]) -> Bytes {
  let locals : Array[Int32] = []
  let central : Array[Int32] = []
  let offsets : Array[Int32] = []
  let mut i = 0
  while i < items.length() {
    offsets.push(locals.length())
    let item = items[i]
    push_u32le(locals, 0x04034B50)
    push_u16le(locals, 20)
    push_u16le(locals, 0)
    push_u16le(locals, item.meth)
    push_u16le(locals, 0)
    push_u16le(locals, 0)
    push_u32le(locals, 0)
    push_u32le(locals, item.payload.length())
    push_u32le(locals, item.uncomp)
    push_u16le(locals, item.name.length())
    push_u16le(locals, 0)
    push_ascii(locals, item.name)
    let mut j = 0
    while j < item.payload.length() {
      locals.push(item.payload[j].to_int())
      j = j + 1
    }
    i = i + 1
  }
  let cd_off = locals.length()
  i = 0
  while i < items.length() {
    let item = items[i]
    push_u32le(central, 0x02014B50)
    push_u16le(central, 20)
    push_u16le(central, 20)
    push_u16le(central, 0)
    push_u16le(central, item.meth)
    push_u16le(central, 0)
    push_u16le(central, 0)
    push_u32le(central, 0)
    push_u32le(central, item.payload.length())
    push_u32le(central, item.uncomp)
    push_u16le(central, item.name.length())
    push_u16le(central, 0)
    push_u16le(central, 0)
    push_u16le(central, 0)
    push_u16le(central, 0)
    push_u32le(central, 0)
    push_u32le(central, offsets[i])
    push_ascii(central, item.name)
    i = i + 1
  }
  let cd_size = central.length()
  push_u32le(central, 0x06054B50)
  push_u16le(central, 0)
  push_u16le(central, 0)
  push_u16le(central, items.length())
  push_u16le(central, items.length())
  push_u32le(central, cd_size)
  push_u32le(central, cd_off)
  push_u16le(central, 0)
  let all : Array[Int32] = []
  i = 0
  while i < locals.length() {
    all.push(locals[i])
    i = i + 1
  }
  i = 0
  while i < central.length() {
    all.push(central[i])
    i = i + 1
  }
  Bytes::makei(all.length(), i => all[i].to_byte())
}

///|
pub fn zip_stored(name : String, data : Bytes) -> Bytes {
  zip_bytes([{ name, meth: 0, payload: data, uncomp: data.length(), }])
}

///|
pub fn zip_deflated(name : String, data : Bytes) -> Bytes {
  let payload = jni_deflate_raw(data)
  zip_bytes([{ name, meth: 8, payload, uncomp: data.length(), }])
}

///|
pub fn zip_pair(first : String, a : Bytes, second : String, b : Bytes) -> Bytes {
  zip_bytes([
    { name: first, meth: 0, payload: a, uncomp: a.length(), },
    { name: second, meth: 0, payload: b, uncomp: b.length(), },
  ])
}
