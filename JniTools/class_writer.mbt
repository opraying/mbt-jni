///|
/// Bytes of one `.class` file. The reader in `classfile.mbt` accepts the
/// subset this writer emits: Utf8, Class, NameAndType, Fieldref, Methodref.
/// Rebuild a fixture with `javap -c -p -v` when checking the bytecode.

///|
pub const ACC_PUBLIC : Int32 = 0x0001

///|
pub const ACC_PRIVATE : Int32 = 0x0002

///|
pub const ACC_STATIC : Int32 = 0x0008

///|
pub const ACC_SUPER : Int32 = 0x0020

///|
pub const ACC_NATIVE : Int32 = 0x0100

///|
priv enum PoolEnt {
  Utf8(String)
  Class(Int32)
  NameType(Int32, Int32)
  FieldRef(Int32, Int32)
  MethodRef(Int32, Int32)
  StringRef(Int32)
}

///|
struct Pool {
  ents : Array[PoolEnt]
}

///|
fn Pool::new() -> Pool {
  { ents: [], }
}

///|
fn Pool::add(self : Pool, ent : PoolEnt) -> Int32 {
  self.ents.push(ent)
  self.ents.length()
}

///|
fn Pool::utf8(self : Pool, text : String) -> Int32 {
  let mut i = 0
  while i < self.ents.length() {
    match self.ents[i] {
      Utf8(have) => if have == text { return i + 1 }
      _ => ()
    }
    i = i + 1
  }
  self.add(Utf8(text))
}

///|
fn Pool::class_of(self : Pool, name : String) -> Int32 {
  let name_idx = self.utf8(name)
  let mut i = 0
  while i < self.ents.length() {
    match self.ents[i] {
      Class(idx) => if idx == name_idx { return i + 1 }
      _ => ()
    }
    i = i + 1
  }
  self.add(Class(name_idx))
}

///|
fn Pool::name_type(self : Pool, name : String, descriptor : String) -> Int32 {
  let n = self.utf8(name)
  let d = self.utf8(descriptor)
  let mut i = 0
  while i < self.ents.length() {
    match self.ents[i] {
      NameType(nn, dd) => if nn == n && dd == d { return i + 1 }
      _ => ()
    }
    i = i + 1
  }
  self.add(NameType(n, d))
}

///|
fn Pool::field_ref(
  self : Pool,
  owner : String,
  name : String,
  descriptor : String,
) -> Int32 {
  let cls = self.class_of(owner)
  let nt = self.name_type(name, descriptor)
  self.add(FieldRef(cls, nt))
}

///|
fn Pool::string_of(self : Pool, text : String) -> Int32 {
  let utf = self.utf8(text)
  self.add(StringRef(utf))
}

///|
fn Pool::method_ref(
  self : Pool,
  owner : String,
  name : String,
  descriptor : String,
) -> Int32 {
  let cls = self.class_of(owner)
  let nt = self.name_type(name, descriptor)
  self.add(MethodRef(cls, nt))
}

///|
pub struct ClassBytes {
  ops : Array[Int32]
}

///|
pub fn ClassBytes::new() -> ClassBytes {
  { ops: [], }
}

///|
pub fn ClassBytes::op(self : ClassBytes, byte : Int32) -> Unit {
  self.ops.push(byte & 255)
}

///|
pub fn ClassBytes::u16(self : ClassBytes, value : Int32) -> Unit {
  self.op(value >> 8)
  self.op(value)
}

///|
pub fn ClassBytes::length(self : ClassBytes) -> Int32 {
  self.ops.length()
}

///|
struct HostField {
  flags : Int32
  name : String
  descriptor : String
}

///|
struct HostMethod {
  flags : Int32
  name : String
  descriptor : String
  code : ClassBytes?
  max_stack : Int32
  max_locals : Int32
  annotations : Array[String]
}

///|
pub struct ClassBuilder {
  name : String
  super_name : String
  interfaces : Array[String]
  fields : Array[HostField]
  methods : Array[HostMethod]
  pool : Pool
}

///|
pub fn ClassBuilder::new(name : String, super_name : String) -> ClassBuilder {
  {
    name,
    super_name,
    interfaces: [],
    fields: [],
    methods: [],
    pool: Pool::new(),
  }
}

///|
pub fn ClassBuilder::add_interface(self : ClassBuilder, name : String) -> Unit {
  self.interfaces.push(name)
}

///|
pub fn ClassBuilder::add_field(
  self : ClassBuilder,
  flags : Int32,
  name : String,
  descriptor : String,
) -> Unit {
  self.fields.push({ flags, name, descriptor, })
}

///|
pub fn ClassBuilder::add_native(
  self : ClassBuilder,
  flags : Int32,
  name : String,
  descriptor : String,
  fast_native : Bool,
  annotations~ : Array[String] = [],
) -> Unit {
  let anns = annotations.copy()
  if fast_native {
    let fast = "Ldalvik/annotation/optimization/FastNative;"
    if !anns.contains(fast) {
      anns.push(fast)
    }
  }
  self.methods.push({
    flags,
    name,
    descriptor,
    code: None,
    max_stack: 0,
    max_locals: 0,
    annotations: anns,
  })
}

///|
pub fn ClassBuilder::add_code(
  self : ClassBuilder,
  flags : Int32,
  name : String,
  descriptor : String,
  code : ClassBytes,
  max_stack : Int32,
  max_locals : Int32,
  annotations~ : Array[String] = [],
) -> Unit {
  self.methods.push({
    flags,
    name,
    descriptor,
    code: Some(code),
    max_stack,
    max_locals,
    annotations: annotations.copy(),
  })
}

///|
pub fn ClassBuilder::string_ref(self : ClassBuilder, text : String) -> Int32 {
  self.pool.string_of(text)
}

///|
pub fn ClassBuilder::method_ref(
  self : ClassBuilder,
  owner : String,
  name : String,
  descriptor : String,
) -> Int32 {
  self.pool.method_ref(owner, name, descriptor)
}

///|
/// `CONSTANT_Class` for `checkcast` / `anewarray` (`[I` for an array type).
pub fn ClassBuilder::class_ref(self : ClassBuilder, name : String) -> Int32 {
  self.pool.class_of(name)
}

///|
pub fn ClassBuilder::field_ref(
  self : ClassBuilder,
  owner : String,
  name : String,
  descriptor : String,
) -> Int32 {
  self.pool.field_ref(owner, name, descriptor)
}

///|
fn ClassBuilder::prepare(self : ClassBuilder) -> Unit {
  ignore(self.pool.class_of(self.name))
  ignore(self.pool.class_of(self.super_name))
  let mut i = 0
  while i < self.interfaces.length() {
    ignore(self.pool.class_of(self.interfaces[i]))
    i = i + 1
  }
  i = 0
  while i < self.fields.length() {
    ignore(self.pool.utf8(self.fields[i].name))
    ignore(self.pool.utf8(self.fields[i].descriptor))
    i = i + 1
  }
  i = 0
  let mut has_annotations = false
  while i < self.methods.length() {
    ignore(self.pool.utf8(self.methods[i].name))
    ignore(self.pool.utf8(self.methods[i].descriptor))
    for ann in self.methods[i].annotations {
      has_annotations = true
      ignore(self.pool.utf8(ann))
    }
    i = i + 1
  }
  ignore(self.pool.utf8("Code"))
  if has_annotations {
    ignore(self.pool.utf8("RuntimeVisibleAnnotations"))
  }
}

///|
pub fn ClassBuilder::emit(self : ClassBuilder) -> Bytes {
  self.prepare()
  let this_idx = self.pool.class_of(self.name)
  let super_idx = self.pool.class_of(self.super_name)
  let iface_idx : Array[Int32] = []
  let mut i = 0
  while i < self.interfaces.length() {
    iface_idx.push(self.pool.class_of(self.interfaces[i]))
    i = i + 1
  }
  let code_utf = self.pool.utf8("Code")
  let anno_utf = if self.methods.iter().any(m => m.annotations.length() > 0) {
    self.pool.utf8("RuntimeVisibleAnnotations")
  } else {
    0
  }
  let buf : Array[Int32] = []
  push_u4(buf, 0xCAFEBABE)
  push_u2(buf, 0)
  // 49 = Java 5. Branching methods then need no StackMapTable, so d8
  // does not warn. Annotations (including @FastNative) are already legal.
  push_u2(buf, 49)
  push_u2(buf, self.pool.ents.length() + 1)
  i = 0
  while i < self.pool.ents.length() {
    emit_ent(buf, self.pool.ents[i])
    i = i + 1
  }
  push_u2(buf, ACC_PUBLIC | ACC_SUPER)
  push_u2(buf, this_idx)
  push_u2(buf, super_idx)
  push_u2(buf, iface_idx.length())
  i = 0
  while i < iface_idx.length() {
    push_u2(buf, iface_idx[i])
    i = i + 1
  }
  push_u2(buf, self.fields.length())
  i = 0
  while i < self.fields.length() {
    let field = self.fields[i]
    push_u2(buf, field.flags)
    push_u2(buf, self.pool.utf8(field.name))
    push_u2(buf, self.pool.utf8(field.descriptor))
    push_u2(buf, 0)
    i = i + 1
  }
  push_u2(buf, self.methods.length())
  i = 0
  while i < self.methods.length() {
    write_method(buf, self.pool, self.methods[i], code_utf, anno_utf)
    i = i + 1
  }
  push_u2(buf, 0)
  bytes_of(buf)
}

///|
fn emit_ent(buf : Array[Int32], ent : PoolEnt) -> Unit {
  match ent {
    Utf8(text) => {
      buf.push(1)
      let raw = text.to_array()
      push_u2(buf, raw.length())
      let mut i = 0
      while i < raw.length() {
        buf.push(raw[i].to_int())
        i = i + 1
      }
    }
    Class(name) => {
      buf.push(7)
      push_u2(buf, name)
    }
    NameType(name, desc) => {
      buf.push(12)
      push_u2(buf, name)
      push_u2(buf, desc)
    }
    FieldRef(cls, nt) => {
      buf.push(9)
      push_u2(buf, cls)
      push_u2(buf, nt)
    }
    MethodRef(cls, nt) => {
      buf.push(10)
      push_u2(buf, cls)
      push_u2(buf, nt)
    }
    StringRef(utf) => {
      buf.push(8)
      push_u2(buf, utf)
    }
  }
}

///|
fn write_method(
  buf : Array[Int32],
  pool : Pool,
  item : HostMethod,
  code_utf : Int32,
  anno_utf : Int32,
) -> Unit {
  push_u2(buf, item.flags)
  push_u2(buf, pool.utf8(item.name))
  push_u2(buf, pool.utf8(item.descriptor))
  let mut attrs = 0
  if item.code is Some(_) {
    attrs = attrs + 1
  }
  if item.annotations.length() > 0 {
    attrs = attrs + 1
  }
  push_u2(buf, attrs)
  match item.code {
    None => ()
    Some(code) => {
      push_u2(buf, code_utf)
      let body = code.ops
      let len = 2 + 2 + 4 + body.length() + 2 + 2
      push_u4(buf, len)
      push_u2(buf, item.max_stack)
      push_u2(buf, item.max_locals)
      push_u4(buf, body.length())
      let mut i = 0
      while i < body.length() {
        buf.push(body[i])
        i = i + 1
      }
      push_u2(buf, 0)
      push_u2(buf, 0)
    }
  }
  if item.annotations.length() > 0 {
    push_u2(buf, anno_utf)
    push_u4(buf, 2 + 4 * item.annotations.length())
    push_u2(buf, item.annotations.length())
    for ann in item.annotations {
      push_u2(buf, pool.utf8(ann))
      push_u2(buf, 0)
    }
  }
}

///|
fn push_u2(buf : Array[Int32], value : Int32) -> Unit {
  buf.push((value >> 8) & 255)
  buf.push(value & 255)
}

///|
fn push_u4(buf : Array[Int32], value : Int32) -> Unit {
  buf.push((value >> 24) & 255)
  buf.push((value >> 16) & 255)
  buf.push((value >> 8) & 255)
  buf.push(value & 255)
}

///|
fn bytes_of(buf : Array[Int32]) -> Bytes {
  Bytes::makei(buf.length(), i => buf[i].to_byte())
}
