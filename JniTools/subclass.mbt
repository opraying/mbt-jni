///|
/// MoonBit side of the generated Java subclasses (`[subclass]` in
/// translation-config.toml). For a configured class `C` this emits, into
/// C's own file:
///
/// - `pub(open) trait CImpl`: one method per overridden Java method, typed
///   from the erased descriptor, with the Java object (`host`) first;
/// - `C::from_impl(target)` (when C has a no-arg constructor): a new
///   `mbt.sub.C` backed by `target`;
/// - `C::register_impl_factory(make)`: for instances Java code creates
///   (WorkManager, FragmentManager, the manifest); one per class, a second
///   call raises. `C::replace_impl_factory(make)` swaps it;
/// - `C::impl_class_name()`: the stub's Java name.
///
/// The bytecode side is `subclass_stub.mbt`.

///|
const ACC_PROTECTED_ : Int32 = 0x0004

///|
const ACC_FINAL_ : Int32 = 0x0010

///|
const ACC_BRIDGE_ : Int32 = 0x0040

///|
const ACC_INTERFACE_ : Int32 = 0x0200

///|
const ACC_ABSTRACT_ : Int32 = 0x0400

///|
const ACC_SYNTHETIC_ : Int32 = 0x1000

///|
fn overridable(meth : RichMethod) -> Bool {
  !meth.is_static &&
  !meth.is_ctor &&
  (meth.access & (ACC_PUBLIC | ACC_PROTECTED_)) != 0 &&
  (meth.access & (ACC_FINAL_ | ACC_BRIDGE_ | ACC_SYNTHETIC_)) == 0
}

///|
/// `Object` methods an interface may redeclare (`Comparator.equals`).
fn object_method(meth : RichMethod) -> Bool {
  (meth.name == "equals" && meth.descriptor == "(Ljava/lang/Object;)Z") ||
  (meth.name == "hashCode" && meth.descriptor == "()I") ||
  (meth.name == "toString" && meth.descriptor == "()Ljava/lang/String;")
}

///|
fn effective_subclass_floor(ir : ClassIr, config : TransConfig) -> Int32 {
  if config.min_sdk <= 1 {
    return config.min_sdk
  }
  if ir.since > config.min_sdk {
    ir.since
  } else {
    config.min_sdk
  }
}

///|
fn api_allowed(meth : RichMethod, floor : Int32) -> Bool {
  if floor <= 1 {
    return true
  }
  (meth.since == 0 || meth.since <= floor) &&
  (meth.removed == 0 || meth.removed > floor)
}

///|
/// Methods the stub overrides: every abstract method without a concrete
/// implementation in the hierarchy, plus the configured names.
fn subclass_methods(
  ir : ClassIr,
  names : Array[String],
  floor : Int32,
) -> Array[RichMethod] {
  let concrete : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if !meth.is_static && (meth.access & ACC_ABSTRACT_) == 0 {
      concrete.set(meth.name + meth.descriptor, true)
    }
  }
  let seen : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  let out : Array[RichMethod] = []
  for meth in ir.methods {
    if !overridable(meth) || !api_allowed(meth, floor) {
      continue
    }
    let sig = meth.name + meth.descriptor
    if seen.contains(sig) {
      continue
    }
    let listed = names.contains(meth.name)
    let open_abstract = (meth.access & ACC_ABSTRACT_) != 0 &&
      !concrete.contains(sig) &&
      !object_method(meth)
    if listed || open_abstract {
      seen.set(sig, true)
      out.push(meth)
    }
  }
  out
}

///|
fn is_interface_ir(ir : ClassIr) -> Bool {
  (ir.access & ACC_INTERFACE_) != 0
}

///|
/// Accessible super constructors (`()V` for an interface), ordered
/// deterministically: fewest parameters first, then descriptor lexical order.
fn subclass_ctors(ir : ClassIr, floor : Int32) -> Array[String] {
  if is_interface_ir(ir) {
    return ["()V"]
  }
  let out : Array[String] = []
  for meth in ir.methods {
    if meth.is_ctor &&
      meth.declared == ir.binary &&
      (meth.access & (ACC_PUBLIC | ACC_PROTECTED_)) != 0 &&
      api_allowed(meth, floor) &&
      !out.contains(meth.descriptor) {
      out.push(meth.descriptor)
    }
  }
  // Sort deterministically by (arg_count, descriptor).
  let mut i = 1
  while i < out.length() {
    let key = out[i]
    let k_n = arg_count(key)
    let mut j = i
    while j > 0 {
      let prev = out[j - 1]
      let p_n = arg_count(prev)
      if p_n > k_n || (p_n == k_n && str_cmp(prev, key) > 0) {
        out[j] = prev
        j = j - 1
      } else {
        break
      }
    }
    out[j] = key
    i = i + 1
  }
  out
}

///|
fn java_type_to_desc(raw : String) -> String {
  let mut s = trim(raw)
  let mut arr = ""
  while ends_with(s, "[]") {
    arr = arr + "["
    s = trim(slice_between(s, 0, s.length() - 2))
  }
  let base = if s == "void" {
    "V"
  } else if s == "boolean" {
    "Z"
  } else if s == "byte" {
    "B"
  } else if s == "char" {
    "C"
  } else if s == "short" {
    "S"
  } else if s == "int" {
    "I"
  } else if s == "long" {
    "J"
  } else if s == "float" {
    "F"
  } else if s == "double" {
    "D"
  } else if s == "String" {
    "Ljava/lang/String;"
  } else if s == "CharSequence" {
    "Ljava/lang/CharSequence;"
  } else if s == "Object" {
    "Ljava/lang/Object;"
  } else if starts_with(s, "L") && ends_with(s, ";") {
    dots_to_slashes(s)
  } else {
    "L" + dots_to_slashes(s) + ";"
  }
  arr + base
}

///|
fn norm_annotation_desc(tok : String) -> String {
  let raw = if starts_with(tok, "@") {
    slice_between(tok, 1, tok.length())
  } else {
    tok
  }
  let clean = dots_to_slashes(trim(raw))
  if starts_with(clean, "L") && ends_with(clean, ";") {
    clean
  } else {
    "L" + clean + ";"
  }
}

///|
fn split_top_commas(text : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for c in text {
    if c == ',' {
      let item = trim(buf.to_string())
      if item != "" {
        out.push(item)
      }
      buf.reset()
    } else {
      buf.write_char(c)
    }
  }
  let last = trim(buf.to_string())
  if last != "" {
    out.push(last)
  }
  out
}

///|
/// Parses a `[subclass_methods]` spec such as:
/// - `"@android.webkit.JavascriptInterface public void postMessage(String)"`
/// - `"@android/webkit/JavascriptInterface postMessage (Ljava/lang/String;)V"`
fn parse_synthetic_method(
  spec : String,
) -> (String, String, String, Array[String])? {
  let annotations : Array[String] = []
  let mut rest = trim(spec)
  while rest != "" {
    if starts_with(rest, "@") {
      let parts = split_spaces(rest)
      annotations.push(norm_annotation_desc(parts[0]))
      let skip = parts[0].length()
      rest = trim(slice_between(rest, skip, rest.length()))
    } else {
      let parts = split_spaces(rest)
      let w = parts[0]
      if w == "public" || w == "protected" || w == "abstract" || w == "final" {
        rest = trim(slice_between(rest, w.length(), rest.length()))
      } else {
        break
      }
    }
  }
  if rest == "" {
    return None
  }
  let words = split_spaces(rest)
  if words.length() >= 2 && starts_with(words[1], "(") {
    let key = if words.length() >= 3 { words[2] } else { snake(words[0]) }
    return Some((words[0], words[1], key, annotations))
  }
  let n = rest.length()
  let mut lp = -1
  let mut rp = -1
  for i in 0..<n {
    let cu = rest.code_unit_at(i).to_int()
    if cu == '('.to_int() && lp < 0 {
      lp = i
    } else if cu == ')'.to_int() {
      rp = i
    }
  }
  if lp <= 0 || rp < lp {
    return None
  }
  let head_parts = split_spaces(trim(slice_between(rest, 0, lp)))
  if head_parts.length() < 2 {
    return None
  }
  let name = head_parts[head_parts.length() - 1]
  let ret_java = head_parts[head_parts.length() - 2]
  let params_text = trim(slice_between(rest, lp + 1, rp))
  let arg_descs = StringBuilder()
  if params_text != "" {
    for raw_p in split_top_commas(params_text) {
      let mut p = trim(raw_p)
      while starts_with(p, "@") {
        let pp = split_spaces(p)
        p = trim(slice_between(p, pp[0].length(), p.length()))
      }
      let pwords = split_spaces(p)
      if pwords.length() == 0 {
        return None
      }
      arg_descs.write_string(java_type_to_desc(pwords[0]))
    }
  }
  let desc = "(" + arg_descs.to_string() + ")" + java_type_to_desc(ret_java)
  Some((name, desc, snake(name), annotations))
}

///|
/// The stub description for `ir`, or `None` when it is not configured or
/// cannot be subclassed (final, no accessible constructor).
pub fn subclass_spec(ir : ClassIr, config : TransConfig) -> StubSpec? {
  if !config.has_subclass(ir.binary) {
    return None
  }
  if (ir.access & ACC_FINAL_) != 0 {
    return None
  }
  let base_names = match config.subclass.get(ir.binary) {
    Some(n) => n
    None => []
  }
  let manual_names = match config.subclass_manual.get(ir.binary) {
    Some(n) => n
    None => []
  }
  let all_names : Array[String] = base_names.copy()
  for m in manual_names {
    if !all_names.contains(m) {
      all_names.push(m)
    }
  }
  let floor = effective_subclass_floor(ir, config)
  let ctors = subclass_ctors(ir, floor)
  let methods = subclass_methods(ir, all_names, floor)
  let iface = is_interface_ir(ir)
  let plain_abstract = !iface && (ir.access & ACC_ABSTRACT_) != 0
  let stub_methods : Array[StubMethod] = methods.map(m => {
    let is_void = match @JniEncode.MethodDesc::parse(m.descriptor) {
      Ok(desc) => desc.ret is Void
      Err(_) => false
    }
    let manual = manual_names.contains(m.name)
    {
      name: m.name,
      descriptor: m.descriptor,
      key: m.moon_name,
      call_super: is_void &&
      !iface &&
      (m.access & ACC_ABSTRACT_) == 0 &&
      !manual,
      annotations: [],
    }
  })
  let used_keys : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for sm in stub_methods {
    used_keys.set(sm.key, true)
  }
  match config.subclass_methods.get(ir.binary) {
    None => ()
    Some(specs) =>
      for raw in specs {
        match parse_synthetic_method(raw) {
          None => ()
          Some((mname, mdesc, base_key, manns)) => {
            let mut key = base_key
            let mut n = 2
            while used_keys.contains(key) {
              key = base_key + "_" + n.to_string()
              n = n + 1
            }
            used_keys.set(key, true)
            stub_methods.push({
              name: mname,
              descriptor: mdesc,
              key,
              call_super: false,
              annotations: manns,
            })
          }
        }
      }
  }
  if ctors.length() == 0 || (stub_methods.length() == 0 && !plain_abstract) {
    return None
  }
  let ifaces : Array[String] = if iface { [ir.binary] } else { [] }
  match config.subclass_interfaces.get(ir.binary) {
    None => ()
    Some(extras) =>
      for extra in extras {
        let sl = dots_to_slashes(trim(extra))
        if sl != "" && !ifaces.contains(sl) {
          ifaces.push(sl)
        }
      }
  }
  Some({
    name: stub_name(ir.binary),
    super_name: if iface {
      "java/lang/Object"
    } else {
      ir.binary
    },
    interfaces: ifaces,
    ctors,
    methods: stub_methods,
  })
}

///|
fn unbox_name(ty : @JniEncode.JType) -> String {
  match ty {
    Boolean => "bool"
    Byte => "byte"
    Char => "char"
    Short => "short"
    Int => "int"
    Long => "long"
    Float => "float"
    Double => "double"
    _ => ""
  }
}

///|
/// `(name, type)` of a constructor's parameters, concrete wrapper types.
fn ctor_params(
  ir : ClassIr,
  descriptor : String,
  config : TransConfig,
  pkg : String,
) -> Array[(String, String, @JniEncode.JType, NullKind)] {
  let out : Array[(String, String, @JniEncode.JType, NullKind)] = []
  let ctor = ir.methods.search_by(m => {
    m.is_ctor && m.declared == ir.binary && m.descriptor == descriptor
  })
  for i, arg in arg_types(descriptor) {
    let (names, kinds) = match ctor {
      Some(k) => (ir.methods[k].param_names, ir.methods[k].param_null)
      None => ([], [])
    }
    let kind = if i < kinds.length() { kinds[i] } else { Unknown }
    let raw = if i < names.length() { names[i] } else { "" }
    let base = if raw == "" || !is_plain_ident(raw) {
      "arg" + i.to_string()
    } else {
      snake(raw)
    }
    let name = if is_moon_keyword(base) ||
      base == "target" ||
      base == "args" ||
      base == "handle" {
      base + "_"
    } else {
      base
    }
    out.push((name, typed_of(arg, kind, config, pkg, true), arg, kind))
  }
  out
}

///|
fn arg_setter(ty : @JniEncode.JType) -> String {
  match ty {
    Boolean => "set_bool"
    Byte => "set_byte"
    Char => "set_u16"
    Short => "set_i16"
    Int => "set_i32"
    Long => "set_i64"
    Float => "set_f32"
    Double => "set_f64"
    _ => "set_obj"
  }
}

///|
/// The constructor call shared by `from_impl` and `new_subclass`: `handle`
/// is in scope; the parameters are `params`.
fn write_stub_new(
  buf : StringBuilder,
  moon : String,
  cell : String,
  params : Array[(String, String, @JniEncode.JType, NullKind)],
  release : Bool,
) -> Unit {
  buf.write_string(
    "  let args = @JniRuntime.Args::make(" +
    (params.length() + 1).to_string() +
    ")\n",
  )
  buf.write_string("  args.set_i64(0, handle)\n")
  let held : Array[String] = []
  for i, p in params {
    let (name, ty, jty, kind) = p
    let slot = (i + 1).to_string()
    match jty {
      Object(_) | Array(_) => {
        let h = "held" + i.to_string()
        let optional = kind is Nullable
        let text = ty.has_prefix("String")
        let conv = fn(v : String, pad : String) {
          if text {
            "match @JniRuntime.jstring(" +
            v +
            ") {\n" +
            pad +
            "  Some(obj) => obj\n" +
            pad +
            "  None => @JniRuntime.null_object()\n" +
            pad +
            "}"
          } else {
            v + ".as_jobject()"
          }
        }
        if optional {
          buf.write_string(
            "  let " +
            h +
            " = match " +
            name +
            " {\n    None => @JniRuntime.null_object()\n    Some(value) => " +
            conv("value", "    ") +
            "\n  }\n",
          )
        } else {
          buf.write_string("  let " + h + " = " + conv(name, "  ") + "\n")
        }
        buf.write_string("  args.set_obj(" + slot + ", " + h + ")\n")
        held.push(h)
      }
      _ =>
        buf.write_string(
          "  args." + arg_setter(jty) + "(" + slot + ", " + name + ")\n",
        )
    }
  }
  buf.write_string("  let made = " + cell + ".invoke_new(args)\n")
  for h in held {
    buf.write_string("  @JniRuntime.keepalive(" + h + ")\n")
  }
  buf.write_string(
    "  match made {\n    Some(obj) => " +
    moon +
    "::from_jobject(obj)\n    None => {\n",
  )
  if release {
    buf.write_string("      @JniRuntime.drop_override(handle)\n")
  }
  buf.write_string(
    "      @JniRuntime.check_jni()\n      raise @JniRuntime.JniError::Missing\n    }\n  }\n}\n\n",
  )
}

///|
fn nonvirtual_invoke_name(ty : @JniEncode.JType) -> String {
  match ty {
    Void => "invoke_nonvirtual_void"
    Boolean => "invoke_nonvirtual_bool"
    Byte => "invoke_nonvirtual_byte"
    Char => "invoke_nonvirtual_char"
    Short => "invoke_nonvirtual_i16"
    Int => "invoke_nonvirtual_i32"
    Long => "invoke_nonvirtual_i64"
    Float => "invoke_nonvirtual_f32"
    Double => "invoke_nonvirtual_f64"
    Object(name) if name == "java/lang/String" => "invoke_nonvirtual_string"
    Object(_) | Array(_) => "invoke_nonvirtual_obj"
  }
}

///|
fn emit_super_bridge(
  buf : StringBuilder,
  spec : StubSpec,
  m : StubMethod,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  moon : String,
  host : String,
  config : TransConfig,
  pkg : String,
  guard_since : Int32,
) -> Unit {
  let cell = "m_" + snake(moon) + "_super_" + m.key
  buf.write_string(
    "let " +
    cell +
    " : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b\"" +
    spec.super_name +
    "\", b\"" +
    m.name +
    "\", b\"" +
    m.descriptor +
    "\", false)\n\n",
  )
  let pslots : Array[String] = ["self : " + host]
  for i, arg in desc.args {
    let kind = if i < meth.param_null.length() {
      meth.param_null[i]
    } else {
      Unknown
    }
    let ty = field_moon_ty(jtype_desc(arg), kind, config, pkg, false)
    pslots.push("a" + i.to_string() + " : " + ty)
  }
  let ret_desc = jtype_desc(desc.ret)
  let ret_ty = field_moon_ty(ret_desc, meth.ret_null, config, pkg, false)
  buf.write_string(
    "///|\n/// Calls `super." +
    m.name +
    "` non-virtually on `" +
    dotted(spec.super_name) +
    "`.\n",
  )
  buf.write_string(
    "pub fn " +
    moon +
    "::super_" +
    m.key +
    "(" +
    pslots.join(", ") +
    ") -> " +
    ret_ty +
    " raise @JniRuntime.JniError {\n",
  )
  if guard_since > 0 {
    buf.write_string(
      "  @JniRuntime.require_api(" + guard_since.to_string() + ")\n",
    )
  }
  buf.write_string(
    "  let super_cls = match @JniRuntime.cached_class(b\"" +
    spec.super_name +
    "\") {\n    Some(c) => c\n    None => raise @JniRuntime.JniError::Missing\n  }\n",
  )
  let n = desc.args.length()
  if n == 0 {
    buf.write_string("  let args = @JniRuntime.Args::make(0)\n")
  } else {
    buf.write_string(
      "  let args = " + cell + ".borrow_args(" + n.to_string() + ")\n",
    )
  }
  let held : Array[String] = []
  let mut has_strings = false
  for i, arg in desc.args {
    let kind = if i < meth.param_null.length() {
      meth.param_null[i]
    } else {
      Unknown
    }
    let optional = !(kind is NonNull)
    let avar = "a" + i.to_string()
    let idx = i.to_string()
    match arg {
      Object(name) if name == "java/lang/String" => {
        has_strings = true
        let setter = if optional { "set_string_opt" } else { "set_string" }
        buf.write_string("  args." + setter + "(" + idx + ", " + avar + ")\n")
      }
      Object(_) | Array(_) => {
        let h = "held" + idx
        if optional {
          buf.write_string(
            "  let " +
            h +
            " = match " +
            avar +
            " {\n    None => @JniRuntime.null_object()\n    Some(v) => v.as_jobject()\n  }\n",
          )
        } else {
          buf.write_string("  let " + h + " = " + avar + ".as_jobject()\n")
        }
        buf.write_string("  args.set_obj(" + idx + ", " + h + ")\n")
        held.push(h)
      }
      prim =>
        buf.write_string(
          "  args." + arg_setter(prim) + "(" + idx + ", " + avar + ")\n",
        )
    }
  }
  let inv = nonvirtual_invoke_name(desc.ret)
  let finish = fn() {
    if has_strings {
      buf.write_string("  args.drop_locals()\n")
    }
    if n > 0 {
      buf.write_string("  " + cell + ".release_args()\n")
    }
    for h in held {
      buf.write_string("  @JniRuntime.keepalive(" + h + ")\n")
    }
    buf.write_string("  @JniRuntime.check_jni()\n")
  }
  match desc.ret {
    Void => {
      buf.write_string("  " + cell + "." + inv + "(self.0, super_cls, args)\n")
      finish()
    }
    Object(name) if name == "java/lang/String" => {
      buf.write_string(
        "  let value = " + cell + "." + inv + "(self.0, super_cls, args)\n",
      )
      finish()
      if meth.ret_null is NonNull {
        buf.write_string(
          "  match value {\n    None => {\n      @JniRuntime.abort_null()\n      \"\"\n    }\n    Some(s) => s\n  }\n",
        )
      } else {
        buf.write_string("  value\n")
      }
    }
    Object(_) | Array(_) => {
      buf.write_string(
        "  let value = " + cell + "." + inv + "(self.0, super_cls, args)\n",
      )
      finish()
      buf.write_string("  match value {\n")
      buf.write_string(
        object_match(ret_desc, meth.ret_null, config, pkg, "    "),
      )
      buf.write_string("  }\n")
    }
    _ => {
      buf.write_string(
        "  let value = " + cell + "." + inv + "(self.0, super_cls, args)\n",
      )
      finish()
      buf.write_string("  value\n")
    }
  }
  buf.write_string("}\n\n")
}

///|
fn fast_signature_kind(desc : @JniEncode.MethodDesc) -> String? {
  match desc.ret {
    Void =>
      match desc.args {
        [] => Some("V")
        [Int] => Some("IV")
        [Int, Int] => Some("IIV")
        [Int, Int, Int, Int] => Some("IIIIV")
        [Boolean, Int, Int, Int, Int] => Some("ZIIIIV")
        [Object(_)] => Some("LV")
        _ => None
      }
    Boolean =>
      match desc.args {
        [Object(_)] => Some("LZ")
        _ => None
      }
    _ => None
  }
}

///|
/// The MoonBit code for `ir`'s stub (empty when `subclass_spec` is `None`).
pub fn emit_subclass(ir : ClassIr, config : TransConfig) -> String {
  let spec = match subclass_spec(ir, config) {
    None => return ""
    Some(s) => s
  }
  let pkg = binary_package(ir.binary)
  let moon = ir.moon_name
  let host = moon + erased_args(ir.binary)
  let trait_name = moon + "Impl"
  let dispatch = "dispatch_" + snake(moon) + "_impl"
  let fast_dispatch = dispatch + "_fast"
  let java_name = dotted(spec.name)
  let iface = is_interface_ir(ir)
  let guard_since : Int32 = if config.min_sdk > 1 && ir.since > config.min_sdk {
    ir.since
  } else {
    0
  }
  let has_trait = spec.methods.length() > 0
  let mut has_fast = false
  let by_key : @hashmap.HashMap[String, RichMethod] = @hashmap.HashMap::HashMap([],
  )
  let super_keys : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if overridable(meth) {
      for m in spec.methods {
        if m.name == meth.name &&
          m.descriptor == meth.descriptor &&
          !by_key.contains(m.key) {
          by_key.set(m.key, meth)
          if !iface && (meth.access & ACC_ABSTRACT_) == 0 {
            super_keys.set(m.key, true)
          }
        }
      }
    }
  }
  for m in spec.methods {
    if !by_key.contains(m.key) {
      by_key.set(m.key, {
        owner: ir.binary,
        declared: ir.binary,
        name: m.name,
        descriptor: m.descriptor,
        access: ACC_PUBLIC,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: m.key,
        pinned: false,
        param_names: [],
      })
    }
  }
  let buf = StringBuilder()
  if has_trait {
    let decls = StringBuilder()
    let supers = StringBuilder()
    let defaults = StringBuilder()
    let bodies = StringBuilder()
    let fast_bodies = StringBuilder()
    for m in spec.methods {
      let meth = match by_key.get(m.key) {
        Some(x) => x
        None => continue
      }
      let desc = match @JniEncode.MethodDesc::parse(m.descriptor) {
        Ok(d) => d
        Err(_) => continue
      }
      let tys : Array[String] = [host]
      let blanks : Array[String] = ["_self", "_host"]
      let fwd_params : Array[String] = ["_self", "host"]
      let fwd_args : Array[String] = []
      bodies.write_string("    \"" + m.key + "\" => {\n")
      let call_args : Array[String] = ["host"]
      for i, arg in desc.args {
        let kind = if i < meth.param_null.length() {
          meth.param_null[i]
        } else {
          Unknown
        }
        let arg_desc = jtype_desc(arg)
        tys.push(field_moon_ty(arg_desc, kind, config, pkg, false))
        let pvar = "a" + i.to_string()
        blanks.push("_" + pvar)
        fwd_params.push(pvar)
        fwd_args.push(pvar)
        let slot = "args[" + (i + 1).to_string() + "]"
        match arg {
          Object(_) | Array(_) => {
            bodies.write_string(
              "      let " + pvar + " = match " + slot + " {\n",
            )
            bodies.write_string(
              object_match(arg_desc, kind, config, pkg, "        "),
            )
            bodies.write_string("      }\n")
          }
          _ =>
            bodies.write_string(
              "      let " +
              pvar +
              " = @JniRuntime.unbox_" +
              unbox_name(arg) +
              "(" +
              slot +
              ")\n",
            )
        }
        call_args.push(pvar)
      }
      let ret_desc = jtype_desc(desc.ret)
      let ret_ty = field_moon_ty(ret_desc, meth.ret_null, config, pkg, false)
      let can_super = super_keys.contains(m.key)
      if can_super {
        emit_super_bridge(
          supers, spec, m, meth, desc, moon, host, config, pkg, guard_since,
        )
      }
      let defaulted = m.call_super || can_super
      decls.write_string(
        "  " +
        m.key +
        "(Self, " +
        tys.join(", ") +
        ") -> " +
        ret_ty +
        " raise" +
        (if defaulted { " = _" } else { "" }) +
        "\n",
      )
      if m.call_super {
        defaults.write_string(
          "///|\n/// Java already ran `super." +
          m.name +
          "`.\nimpl " +
          trait_name +
          " with " +
          m.key +
          "(" +
          blanks.join(", ") +
          ") {\n  ()\n}\n\n",
        )
      } else if can_super {
        defaults.write_string(
          "///|\n/// Calls `super." +
          m.name +
          "`.\nimpl " +
          trait_name +
          " with " +
          m.key +
          "(" +
          fwd_params.join(", ") +
          ") {\n  " +
          moon +
          "::super_" +
          m.key +
          "(host" +
          (if fwd_args.length() == 0 { "" } else { ", " + fwd_args.join(", ") }) +
          ")\n}\n\n",
        )
      }
      let call = "target." + m.key + "(" + call_args.join(", ") + ")"
      let optional = !(meth.ret_null is NonNull)
      match desc.ret {
        Void => bodies.write_string("      " + call + "\n      None\n")
        Object(name) if name == "java/lang/String" =>
          if optional {
            bodies.write_string(
              "      match " +
              call +
              " {\n        None => None\n        Some(text) => @JniRuntime.jstring(text)\n      }\n",
            )
          } else {
            bodies.write_string("      @JniRuntime.jstring(" + call + ")\n")
          }
        Object(_) | Array(_) =>
          if optional {
            bodies.write_string(
              "      match " +
              call +
              " {\n        None => None\n        Some(value) => Some(value.as_jobject())\n      }\n",
            )
          } else {
            bodies.write_string("      Some(" + call + ".as_jobject())\n")
          }
        prim =>
          bodies.write_string(
            "      Some(@JniRuntime.box_" +
            unbox_name(prim) +
            "(" +
            call +
            "))\n",
          )
      }
      bodies.write_string("    }\n")
      match fast_signature_kind(desc) {
        Some(fk) => {
          has_fast = true
          fast_bodies.write_string("    \"" + m.key + "\" => {\n")
          match fk {
            "V" =>
              fast_bodies.write_string(
                "      target." + m.key + "(host)\n      0\n",
              )
            "IV" =>
              fast_bodies.write_string(
                "      target." + m.key + "(host, a0)\n      0\n",
              )
            "IIV" =>
              fast_bodies.write_string(
                "      target." + m.key + "(host, a0, a1)\n      0\n",
              )
            "IIIIV" =>
              fast_bodies.write_string(
                "      target." + m.key + "(host, a0, a1, a2, a3)\n      0\n",
              )
            "ZIIIIV" =>
              fast_bodies.write_string(
                "      target." +
                m.key +
                "(host, a0 != 0, a1, a2, a3, a4)\n      0\n",
              )
            "LV" | "LZ" => {
              let kind0 = if meth.param_null.length() > 0 {
                meth.param_null[0]
              } else {
                Unknown
              }
              let arg0_desc = jtype_desc(desc.args[0])
              fast_bodies.write_string("      let arg0 = match obj0 {\n")
              fast_bodies.write_string(
                object_match(arg0_desc, kind0, config, pkg, "        "),
              )
              fast_bodies.write_string("      }\n")
              if fk == "LZ" {
                fast_bodies.write_string(
                  "      if target." + m.key + "(host, arg0) { 1 } else { 0 }\n",
                )
              } else {
                fast_bodies.write_string(
                  "      target." + m.key + "(host, arg0)\n      0\n",
                )
              }
            }
            _ => fast_bodies.write_string("      0\n")
          }
          fast_bodies.write_string("    }\n")
        }
        None => ()
      }
    }
    buf.write_string(
      "/// MoonBit side of `" +
      java_name +
      "`, a generated Java " +
      (if iface { "class implementing" } else { "subclass of" }) +
      " this type.\n/// Each method gets the Java object first. A `raise` becomes a\n" +
      "/// `RuntimeException` in Java. Methods marked `= _` default to nothing (when\n" +
      "/// void auto-super runs first) or call `super_<method>`.\n",
    )
    buf.write_string(
      "pub(open) trait " + trait_name + " {\n" + decls.to_string() + "}\n\n",
    )
    buf.write_string(supers.to_string())
    buf.write_string(defaults.to_string())
    buf.write_string(
      "///|\nfn " +
      dispatch +
      "(\n  target : &" +
      trait_name +
      ",\n  obj : @JniRuntime.JObject,\n  key : String,\n  args : Array[@JniRuntime.JObject?],\n) -> @JniRuntime.JObject? raise {\n",
    )
    buf.write_string("  ignore(args)\n")
    buf.write_string(
      "  let host : " + host + " = " + moon + "::from_jobject(obj)\n",
    )
    buf.write_string("  match key {\n")
    buf.write_string(bodies.to_string())
    buf.write_string("    _ => None\n  }\n}\n\n")
    if has_fast {
      buf.write_string(
        "///|\nfn " +
        fast_dispatch +
        "(\n  target : &" +
        trait_name +
        ",\n  obj : @JniRuntime.JObject,\n  key : String,\n  obj0 : @JniRuntime.JObject?,\n  a0 : Int,\n  a1 : Int,\n  a2 : Int,\n  a3 : Int,\n  a4 : Int,\n) -> Int raise {\n",
      )
      buf.write_string(
        "  ignore(obj0)\n  ignore(a0)\n  ignore(a1)\n  ignore(a2)\n  ignore(a3)\n  ignore(a4)\n",
      )
      buf.write_string(
        "  let host : " + host + " = " + moon + "::from_jobject(obj)\n",
      )
      buf.write_string("  match key {\n")
      buf.write_string(fast_bodies.to_string())
      buf.write_string("    _ => 0\n  }\n}\n\n")
    }
  }
  let used_ctors : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for idx, ctor_desc in spec.ctors {
    let params = ctor_params(ir, ctor_desc, config, pkg)
    let suf = if idx == 0 {
      ""
    } else {
      let base_suf = arg_suffix(ctor_desc, "()V")
      let mut cand = base_suf
      let mut k = 2
      while used_ctors.contains(cand) {
        cand = base_suf + "_" + k.to_string()
        k = k + 1
      }
      used_ctors.set(cand, true)
      cand
    }
    let fn_suffix = if suf == "" { "" } else { "_" + suf }
    let cell = "m_" + snake(moon) + "_impl_new" + fn_suffix
    buf.write_string(
      "let " +
      cell +
      " : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b\"" +
      spec.name +
      "\", b\"<init>\", b\"(J" +
      slice_between(ctor_desc, 1, ctor_desc.length()) +
      "\", false)\n",
    )
    let plist = params.map(p => p.0 + " : " + p.1)
    if has_trait {
      buf.write_string(
        "/// A new `" +
        java_name +
        "` whose overridden methods call `target`.\n" +
        "/// The Java object owns `target`: it is released after the object is\n" +
        "/// collected. Keep a `JWeak`, not the object itself, inside `target`.\n",
      )
      buf.write_string(
        "pub fn " +
        moon +
        "::from_impl" +
        fn_suffix +
        "(" +
        (["target : &" + trait_name] + plist).join(", ") +
        ") -> " +
        host +
        " raise @JniRuntime.JniError {\n",
      )
      if guard_since > 0 {
        buf.write_string(
          "  @JniRuntime.require_api(" + guard_since.to_string() + ")\n",
        )
      }
      if has_fast {
        buf.write_string(
          "  let handle = @JniRuntime.pin_override_fast(\n    (obj, key, args) => " +
          dispatch +
          "(target, obj, key, args),\n    (obj, key, obj0, a0, a1, a2, a3, a4) => " +
          fast_dispatch +
          "(target, obj, key, obj0, a0, a1, a2, a3, a4),\n  )\n",
        )
      } else {
        buf.write_string(
          "  let handle = @JniRuntime.pin_override((obj, key, args) => " +
          dispatch +
          "(target, obj, key, args))\n",
        )
      }
      write_stub_new(buf, moon, cell, params, true)
      if guard_since > 0 {
        buf.write_string(
          "///|\n/// Whether `" +
          moon +
          "::from_impl" +
          fn_suffix +
          "` is available on the running Android API level (since API " +
          guard_since.to_string() +
          ").\npub fn " +
          moon +
          "::from_impl" +
          fn_suffix +
          "_available() -> Bool {\n  @JniRuntime.api_available(" +
          guard_since.to_string() +
          ")\n}\n\n",
        )
      }
    } else {
      buf.write_string(
        "/// A new `" +
        java_name +
        "`: this abstract class has no abstract methods.\n",
      )
      buf.write_string(
        "pub fn " +
        moon +
        "::new_subclass" +
        fn_suffix +
        "(" +
        plist.join(", ") +
        ") -> " +
        host +
        " raise @JniRuntime.JniError {\n",
      )
      if guard_since > 0 {
        buf.write_string(
          "  @JniRuntime.require_api(" + guard_since.to_string() + ")\n",
        )
      }
      buf.write_string("  let handle = 0L\n")
      write_stub_new(buf, moon, cell, params, false)
      if guard_since > 0 {
        buf.write_string(
          "///|\n/// Whether `" +
          moon +
          "::new_subclass" +
          fn_suffix +
          "` is available on the running Android API level (since API " +
          guard_since.to_string() +
          ").\npub fn " +
          moon +
          "::new_subclass" +
          fn_suffix +
          "_available() -> Bool {\n  @JniRuntime.api_available(" +
          guard_since.to_string() +
          ")\n}\n\n",
        )
      }
    }
  }
  if has_trait {
    buf.write_string(
      "/// Java code that creates `" +
      java_name +
      "` itself (WorkManager, FragmentManager,\n" +
      "/// a manifest entry) gets its MoonBit side from `make`. One factory per class:\n" +
      "/// raises `JniError` (`IllegalStateException`) when one is registered already;\n" +
      "/// use `" +
      moon +
      "::replace_impl_factory` to swap it.\n",
    )
    write_factory_fn(
      buf,
      moon,
      host,
      trait_name,
      dispatch,
      fast_dispatch,
      has_fast,
      spec.name,
      "register",
    )
    buf.write_string(
      "/// Installs `make` as the factory of `" +
      java_name +
      "`, replacing an earlier one\n" +
      "/// (or registering the first). A Java constructor already running the old\n" +
      "/// factory finishes with it; the old factory is released after.\n",
    )
    write_factory_fn(
      buf,
      moon,
      host,
      trait_name,
      dispatch,
      fast_dispatch,
      has_fast,
      spec.name,
      "replace",
    )
  }
  buf.write_string(
    "/// `" + java_name + "`, for `Class` arguments and manifests.\n",
  )
  buf.write_string(
    "pub fn " +
    moon +
    "::impl_class_name() -> String {\n  \"" +
    java_name +
    "\"\n}\n\n",
  )
  buf.to_string()
}

///|
/// `C::register_impl_factory` / `C::replace_impl_factory` (`verb`).
fn write_factory_fn(
  buf : StringBuilder,
  moon : String,
  host : String,
  trait_name : String,
  dispatch : String,
  fast_dispatch : String,
  has_fast : Bool,
  stub : String,
  verb : String,
) -> Unit {
  buf.write_string(
    "pub fn " +
    moon +
    "::" +
    verb +
    "_impl_factory(make : (" +
    host +
    ") -> &" +
    trait_name +
    " raise) -> Unit raise @JniRuntime.JniError {\n",
  )
  buf.write_string(
    "  @JniRuntime." + verb + "_override_factory(\"" + stub + "\", obj => {\n",
  )
  buf.write_string("    let target = make(" + moon + "::from_jobject(obj))\n")
  if has_fast {
    buf.write_string(
      "    @JniRuntime.pin_override_fast(\n      (stub, key, args) => " +
      dispatch +
      "(target, stub, key, args),\n      (stub, key, obj0, a0, a1, a2, a3, a4) => " +
      fast_dispatch +
      "(target, stub, key, obj0, a0, a1, a2, a3, a4),\n    )\n",
    )
  } else {
    buf.write_string(
      "    @JniRuntime.pin_override((stub, key, args) => " +
      dispatch +
      "(target, stub, key, args))\n",
    )
  }
  buf.write_string("  })\n}\n\n")
}
