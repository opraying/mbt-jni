///|
/// Generated Java subclasses (`[subclass]` in translation-config.toml).
///
/// `generate` writes one `StubSpec` per configured class to
/// `generated/stubs/<Pkg>__<Class>.stub`; JniHostGen turns each into a
/// `.class` at pack time (`stub_class`). A stub `mbt/sub/<binary>`:
///
/// - extends the class (or implements the interface) and has a `long handle`;
/// - per super constructor `(A)V`: `(JA)V` stores a MoonBit handle, and
///   `(A)V` (for Java code that creates the class itself) asks the factory
///   from `MbtHandler.registerFactory` for one; both call `MbtHandler.track`
///   (a `PhantomReference` released by the runtime's `mbt-release` thread);
/// - per overridden method: boxes `[this, args...]`, calls
///   `MbtHandler.call(handle, key, args)`, and unboxes the result. A void
///   method that is not abstract calls `super` first.

///|
pub struct StubMethod {
  name : String
  descriptor : String
  /// The MoonBit method name; the dispatch key.
  key : String
  /// Call `super` before MoonBit (a void method that is not abstract).
  call_super : Bool
  /// JVM descriptors for `RuntimeVisibleAnnotations`.
  annotations : Array[String]
}

///|
pub struct StubSpec {
  name : String
  super_name : String
  interfaces : Array[String]
  /// Super constructor descriptors.
  ctors : Array[String]
  methods : Array[StubMethod]
}

///|
const STUB_PREFIX : String = "mbt/sub/"

///|
const HANDLER : String = "mbt/runtime/MbtHandler"

///|
/// `mbt/sub/<binary>`: one stub per configured class.
pub fn stub_name(binary : String) -> String {
  STUB_PREFIX + binary
}

///|
/// Line format: `class`, `super`, `iface`, `ctor DESC`,
/// `method NAME DESC KEY super|own [ANN...]`.
pub fn StubSpec::to_text(self : StubSpec) -> String {
  let buf = StringBuilder()
  buf.write_string("class " + self.name + "\n")
  buf.write_string("super " + self.super_name + "\n")
  for iface in self.interfaces {
    buf.write_string("iface " + iface + "\n")
  }
  for ctor in self.ctors {
    buf.write_string("ctor " + ctor + "\n")
  }
  for m in self.methods {
    buf.write_string(
      "method " +
      m.name +
      " " +
      m.descriptor +
      " " +
      m.key +
      " " +
      (if m.call_super { "super" } else { "own" }),
    )
    for ann in m.annotations {
      buf.write_string(" " + ann)
    }
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
pub fn StubSpec::parse(text : String) -> StubSpec? {
  let mut name = ""
  let mut super_name = ""
  let interfaces : Array[String] = []
  let ctors : Array[String] = []
  let methods : Array[StubMethod] = []
  for line in split_lines(text) {
    let parts = split_spaces(line)
    if parts.length() == 2 && parts[0] == "class" {
      name = parts[1]
    } else if parts.length() == 2 && parts[0] == "super" {
      super_name = parts[1]
    } else if parts.length() == 2 && parts[0] == "iface" {
      interfaces.push(parts[1])
    } else if parts.length() == 2 && parts[0] == "ctor" {
      ctors.push(parts[1])
    } else if parts.length() >= 5 && parts[0] == "method" {
      let annotations : Array[String] = []
      let mut i = 5
      while i < parts.length() {
        if parts[i] != "" {
          annotations.push(parts[i])
        }
        i = i + 1
      }
      methods.push({
        name: parts[1],
        descriptor: parts[2],
        key: parts[3],
        call_super: parts[4] == "super",
        annotations,
      })
    }
  }
  if name == "" || super_name == "" || ctors.length() == 0 {
    None
  } else {
    Some({ name, super_name, interfaces, ctors, methods, })
  }
}

///|
/// `a/b/C` as `a.b.C`.
pub fn dotted(name : String) -> String {
  name.replace_all(old="/", new=".")
}

///|
fn arg_types(descriptor : String) -> Array[@JniEncode.JType] {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Ok(desc) => desc.args
    Err(_) => []
  }
}

///|
fn ret_type(descriptor : String) -> @JniEncode.JType? {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Ok(desc) => Some(desc.ret)
    Err(_) => None
  }
}

///|
fn slot_size(ty : @JniEncode.JType) -> Int32 {
  match ty {
    Long | Double => 2
    _ => 1
  }
}

///|
fn load_op(code : ClassBytes, ty : @JniEncode.JType, slot : Int32) -> Unit {
  let op = match ty {
    Boolean | Byte | Char | Short | Int => 0x15
    Long => 0x16
    Float => 0x17
    Double => 0x18
    _ => 0x19
  }
  code.op(op)
  code.op(slot)
}

///|
fn push_int(code : ClassBytes, value : Int32) -> Unit {
  if value >= 0 && value <= 5 {
    code.op(0x03 + value)
  } else if value < 128 {
    code.op(0x10)
    code.op(value)
  } else {
    code.op(0x11)
    code.u16(value)
  }
}

///|
/// Loads the arguments after `this` starting at `first`; returns the slots used.
fn load_args(
  code : ClassBytes,
  args : Array[@JniEncode.JType],
  first : Int32,
) -> Int32 {
  let mut slot = first
  for ty in args {
    load_op(code, ty, slot)
    slot = slot + slot_size(ty)
  }
  slot - first
}

///|
fn ldc_w(code : ClassBytes, index : Int32) -> Unit {
  code.op(0x13)
  code.u16(index)
}

///|
fn box_call(builder : ClassBuilder, ty : @JniEncode.JType) -> Int32? {
  let (owner, desc) = match ty {
    Boolean => ("java/lang/Boolean", "(Z)Ljava/lang/Boolean;")
    Byte => ("java/lang/Byte", "(B)Ljava/lang/Byte;")
    Char => ("java/lang/Character", "(C)Ljava/lang/Character;")
    Short => ("java/lang/Short", "(S)Ljava/lang/Short;")
    Int => ("java/lang/Integer", "(I)Ljava/lang/Integer;")
    Long => ("java/lang/Long", "(J)Ljava/lang/Long;")
    Float => ("java/lang/Float", "(F)Ljava/lang/Float;")
    Double => ("java/lang/Double", "(D)Ljava/lang/Double;")
    _ => return None
  }
  Some(builder.method_ref(owner, "valueOf", desc))
}

///|
fn type_internal(ty : @JniEncode.JType) -> String {
  match ty {
    Object(name) => name
    _ => jtype_desc(ty)
  }
}

///|
fn jtype_desc(ty : @JniEncode.JType) -> String {
  match ty {
    Boolean => "Z"
    Byte => "B"
    Char => "C"
    Short => "S"
    Int => "I"
    Long => "J"
    Float => "F"
    Double => "D"
    Void => "V"
    Object(name) => "L" + name + ";"
    Array(inner) => "[" + jtype_desc(inner)
  }
}

///|
fn stub_ctor(
  builder : ClassBuilder,
  spec : StubSpec,
  super_desc : String,
  with_handle : Bool,
) -> Unit {
  let args = arg_types(super_desc)
  let handle = builder.field_ref(spec.name, "handle", "J")
  let track = builder.method_ref(HANDLER, "track", "(Ljava/lang/Object;J)V")
  let init = builder.method_ref(spec.super_name, "<init>", super_desc)
  let code = ClassBytes::new()
  aload(code, 0)
  let first = if with_handle { 3 } else { 1 }
  let used = load_args(code, args, first)
  invokespecial(code, init)
  if with_handle {
    aload(code, 0)
    code.op(0x1F) // lload_1
    code.op(0xB5) // putfield
    code.u16(handle)
  } else {
    let adopt = builder.method_ref(
      HANDLER,
      "adopt",
      "(Ljava/lang/String;Ljava/lang/Object;)J",
    )
    aload(code, 0)
    ldc_w(code, builder.string_ref(spec.name))
    aload(code, 0)
    invokestatic(code, adopt)
    code.op(0xB5)
    code.u16(handle)
  }
  aload(code, 0)
  load_handle(code, handle)
  invokestatic(code, track)
  code.op(0xB1)
  let desc = if with_handle {
    "(J" + slice_between(super_desc, 1, super_desc.length())
  } else {
    super_desc
  }
  let stack = if used + 1 > 4 { used + 1 } else { 4 }
  builder.add_code(ACC_PUBLIC, "<init>", desc, code, stack, first + used)
}

///|
fn fast_call_spec(
  args : Array[@JniEncode.JType],
  ret : @JniEncode.JType?,
) -> (String, String)? {
  match ret {
    None | Some(Void) =>
      match args {
        [] => Some(("callV", "(JLjava/lang/String;Ljava/lang/Object;)V"))
        [Int] => Some(("callIV", "(JLjava/lang/String;Ljava/lang/Object;I)V"))
        [Int, Int] =>
          Some(("callIIV", "(JLjava/lang/String;Ljava/lang/Object;II)V"))
        [Int, Int, Int, Int] =>
          Some(("callIIIIV", "(JLjava/lang/String;Ljava/lang/Object;IIII)V"))
        [Boolean, Int, Int, Int, Int] =>
          Some(("callZIIIIV", "(JLjava/lang/String;Ljava/lang/Object;ZIIII)V"))
        [Object(_)] =>
          Some(
            (
              "callLV", "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)V",
            ),
          )
        _ => None
      }
    Some(Boolean) =>
      match args {
        [Object(_)] =>
          Some(
            (
              "callLZ", "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)Z",
            ),
          )
        _ => None
      }
    _ => None
  }
}

///|
fn stub_method(builder : ClassBuilder, spec : StubSpec, m : StubMethod) -> Unit {
  let args = arg_types(m.descriptor)
  let ret = ret_type(m.descriptor)
  let handle = builder.field_ref(spec.name, "handle", "J")
  let code = ClassBytes::new()
  let mut used = 0
  for ty in args {
    used = used + slot_size(ty)
  }
  if m.call_super {
    aload(code, 0)
    ignore(load_args(code, args, 1))
    invokespecial(
      code,
      builder.method_ref(spec.super_name, m.name, m.descriptor),
    )
  }
  match fast_call_spec(args, ret) {
    Some((helper_name, helper_desc)) => {
      load_handle(code, handle)
      ldc_w(code, builder.string_ref(m.key))
      aload(code, 0)
      ignore(load_args(code, args, 1))
      invokestatic(code, builder.method_ref(HANDLER, helper_name, helper_desc))
      match ret {
        Some(Boolean) => code.op(0xAC) // ireturn
        _ => code.op(0xB1) // return
      }
      let stack = if used + 4 > 8 { used + 4 } else { 8 }
      builder.add_code(
        ACC_PUBLIC,
        m.name,
        m.descriptor,
        code,
        stack,
        used + 1,
        annotations=m.annotations,
      )
      return
    }
    None => ()
  }
  let call = builder.method_ref(
    HANDLER,
    "call",
    "(JLjava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;",
  )
  let object_cls = builder.class_ref("java/lang/Object")
  load_handle(code, handle)
  ldc_w(code, builder.string_ref(m.key))
  push_int(code, args.length() + 1)
  code.op(0xBD) // anewarray
  code.u16(object_cls)
  code.op(0x59) // dup
  code.op(0x03) // iconst_0
  aload(code, 0)
  code.op(0x53) // aastore
  let mut slot = 1
  for i, ty in args {
    code.op(0x59)
    push_int(code, i + 1)
    load_op(code, ty, slot)
    match box_call(builder, ty) {
      Some(index) => invokestatic(code, index)
      None => ()
    }
    code.op(0x53)
    slot = slot + slot_size(ty)
  }
  invokestatic(code, call)
  let unbox = fn(name : String, desc : String, op : Int32) {
    invokestatic(code, builder.method_ref(HANDLER, name, desc))
    code.op(op)
  }
  match ret {
    None | Some(Void) => {
      code.op(0x57) // pop
      code.op(0xB1)
    }
    Some(Boolean) => unbox("toBool", "(Ljava/lang/Object;)Z", 0xAC)
    Some(Byte) => unbox("toByte", "(Ljava/lang/Object;)B", 0xAC)
    Some(Char) => unbox("toChar", "(Ljava/lang/Object;)C", 0xAC)
    Some(Short) => unbox("toShort", "(Ljava/lang/Object;)S", 0xAC)
    Some(Int) => unbox("toInt", "(Ljava/lang/Object;)I", 0xAC)
    Some(Long) => unbox("toLong", "(Ljava/lang/Object;)J", 0xAD)
    Some(Float) => unbox("toFloat", "(Ljava/lang/Object;)F", 0xAE)
    Some(Double) => unbox("toDouble", "(Ljava/lang/Object;)D", 0xAF)
    Some(obj) => {
      code.op(0xC0) // checkcast
      code.u16(builder.class_ref(type_internal(obj)))
      code.op(0xB0)
    }
  }
  // handle (2) + key + array + array + index + value (2), or super's args.
  let stack = if used + 1 > 8 { used + 1 } else { 8 }
  builder.add_code(
    ACC_PUBLIC,
    m.name,
    m.descriptor,
    code,
    stack,
    used + 1,
    annotations=m.annotations,
  )
}

///|
/// The `.class` bytes of one stub.
pub fn stub_class(spec : StubSpec) -> Bytes {
  stub_class_with_lib(spec, "")
}

///|
/// Like `stub_class`, and when `lib_name != ""` emits `<clinit>()V` invoking
/// `MbtHandler.ensureLoaded(lib_name)` so cold-started manifest components
/// (`Service`, `BroadcastReceiver`, `Worker`, Wear OS `TileService`, etc.)
/// load the native library before `MbtHandler.adopt` runs.
pub fn stub_class_with_lib(spec : StubSpec, lib_name : String) -> Bytes {
  let builder = ClassBuilder::new(spec.name, spec.super_name)
  for iface in spec.interfaces {
    builder.add_interface(iface)
  }
  builder.add_field(ACC_PRIVATE, "handle", "J")
  if lib_name != "" {
    let lib = builder.string_ref(lib_name)
    let ensure = builder.method_ref(
      HANDLER,
      "ensureLoaded",
      "(Ljava/lang/String;)V",
    )
    let clinit = ClassBytes::new()
    ldc_w(clinit, lib)
    invokestatic(clinit, ensure)
    clinit.op(0xB1)
    builder.add_code(ACC_STATIC, "<clinit>", "()V", clinit, 2, 0)
  }
  for ctor in spec.ctors {
    stub_ctor(builder, spec, ctor, true)
    stub_ctor(builder, spec, ctor, false)
  }
  for m in spec.methods {
    stub_method(builder, spec, m)
  }
  builder.emit()
}
