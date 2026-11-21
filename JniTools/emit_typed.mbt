///|
/// §3.6 wrapper. Sorted. `None` from `resolve_class` (skip list, missing) emits nothing.
pub fn emit_typed(index : ClassIndex, api : ApiDb, binary : String, config : TransConfig) -> String {
  emit_resolved(index, api, binary, config, ParamIndex::empty(), false, [])
}

///|
/// Same naming as `emit_typed`, but only methods whose Java name is listed.
/// Overload suffixes still see the whole class, so they stay stable.
pub fn emit_typed_named(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
  java_names : Array[String],
) -> String {
  emit_resolved(index, api, binary, config, ParamIndex::empty(), true, java_names)
}

///|
pub fn emit_typed_params(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
  pnames : ParamIndex,
) -> String {
  emit_resolved(index, api, binary, config, pnames, false, [])
}

///|
/// Package emit keeps methods declared on this class. Parents stay reachable
/// through upcasts, so each method is generated once.
pub fn emit_declared(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
  pnames : ParamIndex,
) -> String {
  match resolve_class(index, api, binary, config) {
    None => ""
    Some(ir) => {
      let own : Array[RichMethod] = []
      let mut i = 0
      while i < ir.methods.length() {
        if ir.methods[i].declared == ir.binary {
          own.push(ir.methods[i])
        }
        i = i + 1
      }
      let filtered : ClassIr = {
        binary: ir.binary,
        access: ir.access,
        super_name: ir.super_name,
        interfaces: ir.interfaces,
        signature: ir.signature,
        moon_name: ir.moon_name,
        methods: own,
        fields: ir.fields,
        since: ir.since,
        removed: ir.removed,
        ancestors: ir.ancestors,
      }
      emit_ir(filtered, config, pnames, false, []) +
      emit_forwards(index, api, ir, config, pnames) +
      emit_iteration(ir) +
      emit_sam(ir, config, pnames)
    }
  }
}

///|
fn parent_moon_name(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  meth : RichMethod,
) -> String {
  cached_moon_name(index, api, config, meth.declared, meth.name, meth.descriptor)
}

///|
fn emit_forwards(
  index : ClassIndex,
  api : ApiDb,
  ir : ClassIr,
  config : TransConfig,
  pnames : ParamIndex,
) -> String {
  let buf = StringBuilder()
  let pkg = binary_package(ir.binary)
  let used : Array[String] = [as_name(ir.moon_name)]
  let mut has_cast = false
  let mut i = 0
  while i < ir.methods.length() {
    if ir.methods[i].declared == ir.binary {
      used.push(ir.methods[i].moon_name)
      if ir.methods[i].moon_name == "cast" {
        has_cast = true
      }
    }
    i = i + 1
  }
  let mut f = 0
  while f < ir.fields.length() {
    let base = snake(ir.fields[f].name)
    used.push("get_" + base)
    used.push("set_" + base)
    used.push("get_" + base + "_field")
    used.push("set_" + base + "_field")
    f = f + 1
  }
  if !has_cast {
    buf.write_string(
      "pub fn[T : @JniRuntime.JavaObject] " +
      ir.moon_name +
      "::cast(obj : T) -> " +
      ir.moon_name +
      "? {\n  @JniRuntime.cast(obj.as_jobject())\n}\n\n",
    )
    used.push("cast")
  }
  i = 0
  while i < ir.ancestors.length() {
    used.push(as_name(config.type_name(ir.ancestors[i])))
    i = i + 1
  }
  i = 0
  while i < ir.methods.length() {
    let meth = ir.methods[i]
    if meth.declared != ir.binary &&
      !meth.is_static &&
      !meth.is_ctor &&
      tier_rank(binary_package(meth.declared), config) >= 0 &&
      qual_trait(meth.declared, config, pkg) != "" {
      let call_name = parent_moon_name(index, api, config, meth)
      if call_name != "" && !list_has(used, call_name) && forward_visible(meth, config, pkg, pnames) {
        buf.write_string(emit_forward(ir.moon_name, call_name, meth, config, pkg, pnames))
        used.push(call_name)
      }
    }
    i = i + 1
  }
  buf.to_string()
}

///|
/// `iter()` for every `java.lang.Iterable` / `java.util.Iterator` /
/// `java.util.Enumeration` type and `iter2()` for every `java.util.Map`,
/// so `for x in list.iter()` / `for k, v in map` work. One JNI call per
/// step through `JniRuntime` interface cells. Skipped when the class already
/// has a Java method mapped to that name.
fn emit_iteration(ir : ClassIr) -> String {
  let is_a = fn(binary : String) { ir.binary == binary || list_has(ir.ancestors, binary) }
  let taken = fn(name : String) {
    for meth in ir.methods {
      if meth.moon_name == name {
        return true
      }
    }
    false
  }
  let ty = ir.moon_name
  let buf = StringBuilder()
  let one = if is_a("java/lang/Iterable") {
    Some(("java.lang.Iterable", "java_iterable_iter", "Calls `iterator()` once, then"))
  } else if is_a("java/util/Iterator") {
    Some(("java.util.Iterator", "java_iterator_iter", "Consumes this iterator:"))
  } else if is_a("java/util/Enumeration") {
    Some(("java.util.Enumeration", "java_enumeration_iter", "Consumes this enumeration:"))
  } else {
    None
  }
  match one {
    Some((java, helper, lead)) if !taken("iter") => {
      buf.write_string("/// Iterate this `" + java + "` with MoonBit `Iter`.\n")
      buf.write_string(
        "/// " + lead + " one JNI call per `hasNext`/`next`. Elements are\n",
      )
      buf.write_string(
        "/// `JObject?` (`None` for Java `null`); wrap with `T::from_jobject` or\n/// `@JniRuntime.cast`.\n",
      )
      buf.write_string(
        "pub fn " + ty + "::iter(self : " + ty + ") -> Iter[@JniRuntime.JObject?] {\n  @JniRuntime." +
        helper + "(self.obj)\n}\n\n",
      )
    }
    _ => ()
  }
  if is_a("java/util/Map") && !taken("iter2") {
    buf.write_string("/// Iterate this `java.util.Map` as key/value pairs (`for k, v in map`),\n")
    buf.write_string("/// through `entrySet()`. Keys and values are `JObject?`.\n")
    buf.write_string(
      "pub fn " + ty + "::iter2(self : " + ty + ") -> Iter2[@JniRuntime.JObject?, @JniRuntime.JObject?] {\n  @JniRuntime.java_map_iter2(self.obj)\n}\n\n",
    )
  }
  buf.to_string()
}

///|
fn emit_sam(ir : ClassIr, config : TransConfig, pnames : ParamIndex) -> String {
  if (ir.access & 0x0200) == 0 {
    return ""
  }
  let own : Array[RichMethod] = []
  let mut i = 0
  while i < ir.methods.length() {
    let meth = ir.methods[i]
    if meth.declared == ir.binary && !meth.is_static && !meth.is_ctor {
      own.push(meth)
    }
    i = i + 1
  }
  if own.length() != 1 {
    return ""
  }
  let meth = own[0]
  let pkg = binary_package(ir.binary)
  match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Err(_) => ""
    Ok(desc) =>
      match desc.ret {
        Void => emit_sam_void(ir, meth, desc, config, pkg, pnames)
        _ => ""
      }
  }
}

///|
fn emit_sam_void(
  ir : ClassIr,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  let arg_types : Array[String] = []
  let mut i = 0
  while i < desc.args.length() {
    match sam_concrete(desc.args[i], config, pkg) {
      None => return ""
      Some(ty) => arg_types.push(ty)
    }
    i = i + 1
  }
  let fname = if meth.moon_name == "implement" {
    "implement_" + meth.moon_name
  } else {
    "implement"
  }
  let buf = StringBuilder()
  buf.write_string("pub fn " + ir.moon_name + "::" + fname + "(")
  buf.write_string(meth.moon_name + " : (")
  i = 0
  while i < arg_types.length() {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(arg_types[i])
    i = i + 1
  }
  buf.write_string(") -> Unit) -> " + ir.moon_name + " raise @JniRuntime.JniError {\n")
  let arg_name = if arg_types.length() == 0 { "_args" } else { "args" }
  buf.write_string(
    "  let proxy = @JniRuntime.implement([b\"" + ir.binary + "\"], fn(name, " + arg_name + ") {\n",
  )
  buf.write_string("    if name == \"" + meth.name + "\"")
  if arg_types.length() > 1 {
    return ""
  }
  if arg_types.length() == 0 {
    buf.write_string(" {\n      " + meth.moon_name + "()\n    }\n")
  } else {
    buf.write_string(" && args.length() >= 1 {\n")
    buf.write_string("      match args[0] {\n")
    buf.write_string("        Some(obj) => " + meth.moon_name + "(" + arg_types[0] + "::from_jobject(obj))\n")
    buf.write_string("        None => ()\n")
    buf.write_string("      }\n    }\n")
  }
  buf.write_string("    None\n  })\n  " + ir.moon_name + "::from_jobject(proxy)\n}\n\n")
  ignore(pnames)
  buf.to_string()
}

///|
fn sam_concrete(ty : @JniEncode.JType, config : TransConfig, pkg : String) -> String? {
  match ty {
    Object(name) =>
      if name == "java/lang/String" || name == "java/lang/CharSequence" {
        None
      } else {
        let q = qual_type(name, config, pkg)
        if q == "@JniRuntime.JObject" {
          None
        } else {
          Some(q)
        }
      }
    _ => None
  }
}

///|
fn object_truncated(binary : String, config : TransConfig, pkg : String) -> Bool {
  qual_type(binary, config, pkg) == "@JniRuntime.JObject"
}

///|
fn type_binaries(ty : @JniEncode.JType, out : Array[String]) -> Unit {
  match ty {
    Object(name) =>
      if name != "java/lang/String" && name != "java/lang/CharSequence" {
        out.push(name)
      }
    Array(inner) => type_binaries(inner, out)
    _ => ()
  }
}

///|
fn forward_visible(
  meth : RichMethod,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> Bool {
  ignore(pnames)
  let parent_pkg = binary_package(meth.declared)
  if parent_pkg == pkg {
    return true
  }
  match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Err(_) => false
    Ok(desc) => {
      let bins : Array[String] = []
      type_binaries(desc.ret, bins)
      let mut i = 0
      while i < desc.args.length() {
        type_binaries(desc.args[i], bins)
        i = i + 1
      }
      i = 0
      while i < bins.length() {
        if object_truncated(bins[i], config, pkg) != object_truncated(bins[i], config, parent_pkg) {
          return false
        }
        i = i + 1
      }
      true
    }
  }
}

///|
fn emit_forward(
  ty : String,
  call_name : String,
  meth : RichMethod,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Err(_) => ""
    Ok(desc) =>
      match invoke_for(desc, false, false) {
        None => ""
        Some(_) => {
      let ret = method_ret(ty, meth, desc, config, pkg, pnames)
      let raises = meth.checked_throws.length() > 0
      let raise_txt = if raises { " raise @JniRuntime.JniError" } else { "" }
      let buf = StringBuilder()
      write_javadoc(buf, pnames.doc(meth.declared, meth.name, meth.descriptor))
      write_member_docs(buf, meth.since, meth.removed, meth.signature)
      write_docs_link(buf, meth.declared, docs_method_anchor(meth.declared, meth.name, desc))
      buf.write_string(
        "pub fn" +
        type_clause(desc, config, pkg) +
        " " +
        ty +
        "::" +
        call_name +
        "(" +
        render_slots(ty, meth, desc, config, pkg, pnames) +
        ") -> " +
        ret +
        raise_txt +
        " {\n  self." +
        as_name(config.type_name(meth.declared)) +
        "()." +
        call_name +
        "(" +
        forward_args(desc, meth, pnames) +
        ")\n}\n\n",
      )
      buf.to_string()
        }
      }
  }
}

///|
fn forward_args(
  desc : @JniEncode.MethodDesc,
  meth : RichMethod,
  pnames : ParamIndex,
) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < desc.args.length() {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(slot_name(pnames, meth, i))
    i = i + 1
  }
  buf.to_string()
}

///|
/// Name-only shell: struct, `JavaObject`, upcasts. No methods.
pub fn emit_name_shell(index : ClassIndex, file : ClassFile, config : TransConfig) -> String {
  let ty = config.type_name(file.this_class)
  let pkg = binary_package(file.this_class)
  let buf = StringBuilder()
  buf.write_string("/// java: " + slashes_to_dots(file.this_class) + "\n")
  buf.write_string("/// shell: name only\n")
  buf.write_string("pub struct " + ty + " {\n  priv obj : @JniRuntime.JObject\n}\n\n")
  buf.write_string(emit_java_object(ty, file.this_class))
  buf.write_string(emit_is_trait(ty))
  let ancestors = collect_ancestors(index, file.this_class)
  let used : Array[String] = [as_name(ty)]
  let mut i = 0
  while i < ancestors.length() {
    if binary_package(ancestors[i]) == pkg {
      let witness = as_name(config.type_name(ancestors[i]))
      let bring = !list_has(used, witness)
      if bring {
        used.push(witness)
      }
      buf.write_string(emit_ancestor(ty, ancestors[i], config, pkg, bring))
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn emit_resolved(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
  pnames : ParamIndex,
  only_named : Bool,
  java_names : Array[String],
) -> String {
  match resolve_class(index, api, binary, config) {
    None => ""
    Some(ir) => emit_ir(ir, config, pnames, only_named, java_names)
  }
}

///|
fn emit_ir(
  ir : ClassIr,
  config : TransConfig,
  pnames : ParamIndex,
  only_named : Bool,
  java_names : Array[String],
) -> String {
  let buf = StringBuilder()
  let ty = ir.moon_name
  let pkg = binary_package(ir.binary)
  if !only_named {
    write_javadoc(buf, pnames.class_doc(ir.binary))
    write_member_docs(buf, ir.since, ir.removed, ir.signature)
    write_docs_link(buf, ir.binary, "")
    buf.write_string("/// java: " + slashes_to_dots(ir.binary) + "\n")
    buf.write_string("pub struct " + ty + " {\n  priv obj : @JniRuntime.JObject\n}\n\n")
    buf.write_string(emit_java_object(ty, ir.binary))
    buf.write_string(emit_is_trait(ty))
    let used : Array[String] = [as_name(ty)]
    let mut k = 0
    while k < ir.methods.length() {
      used.push(ir.methods[k].moon_name)
      k = k + 1
    }
    let mut i = 0
    while i < ir.ancestors.length() {
      let witness = as_name(config.type_name(ir.ancestors[i]))
      let bring = !list_has(used, witness)
      if bring {
        used.push(witness)
      }
      buf.write_string(emit_ancestor(ty, ir.ancestors[i], config, pkg, bring))
      i = i + 1
    }
    let moons : Array[String] = []
    k = 0
    while k < ir.methods.length() {
      moons.push(ir.methods[k].moon_name)
      k = k + 1
    }
    let fields = sort_fields(ir.fields)
    i = 0
    while i < fields.length() {
      buf.write_string(emit_rich_field(ty, ir.binary, fields[i], config, pkg, moons))
      i = i + 1
    }
  }
  let methods = sort_rich(ir.methods)
  let mut i = 0
  while i < methods.length() {
    if !only_named || list_has(java_names, methods[i].name) {
      buf.write_string(emit_rich_method(ty, methods[i], config, pkg, pnames))
    }
    i = i + 1
  }
  if ir.binary == "java/lang/CharSequence" {
    buf.write_string(
      "pub impl ToCharSequence for CharSequence with to_char_sequence(self) {\n  self.obj\n}\n\n",
    )
    buf.write_string("pub extend CharSequence with ToCharSequence::{to_char_sequence}\n\n")
  }
  buf.to_string()
}

///|
fn unique_fn(names : Array[String], name : String) -> String {
  if list_has(names, name) {
    name + "_field"
  } else {
    name
  }
}

///|
fn list_has(names : Array[String], name : String) -> Bool {
  let mut i = 0
  while i < names.length() {
    if names[i] == name {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn tier_rank(pkg : String, config : TransConfig) -> Int {
  let mut i = 0
  while i < config.layers.length() {
    if config.layers[i] == pkg {
      return i
    }
    i = i + 1
  }
  -1
}

///|
fn qual_type(binary : String, config : TransConfig, current_pkg : String) -> String {
  let target_pkg = binary_package(binary)
  let pkg = config.package_name(target_pkg)
  let simple = config.type_name(binary)
  let here = config.package_name(current_pkg)
  if pkg == here {
    return simple
  }
  let target_rank = tier_rank(target_pkg, config)
  let self_rank = tier_rank(current_pkg, config)
  if target_rank >= 0 && self_rank >= 0 && target_rank >= self_rank {
    "@JniRuntime.JObject"
  } else {
    "@" + pkg + "." + simple
  }
}

///|
fn as_name(simple : String) -> String {
  "as_" + ident_token(simple)
}

///|
fn qual_trait(binary : String, config : TransConfig, current_pkg : String) -> String {
  let q = qual_type(binary, config, current_pkg)
  if q == "@JniRuntime.JObject" {
    return ""
  }
  let simple = config.type_name(binary)
  let bound_name = "Is" + simple
  if q == simple {
    bound_name
  } else {
    "@" + config.package_name(binary_package(binary)) + "." + bound_name
  }
}

///|
fn emit_is_trait(ty : String) -> String {
  let witness = as_name(ty)
  let bound_name = "Is" + ty
  "pub(open) trait " +
  bound_name +
  " {\n  " +
  witness +
  "(Self) -> " +
  ty +
  "\n}\n\n" +
  "pub impl " +
  bound_name +
  " for " +
  ty +
  " with " +
  witness +
  "(self) {\n  self\n}\n\n" +
  "pub extend " +
  ty +
  " with " +
  bound_name +
  "::{" +
  witness +
  "}\n\n"
}

///|
fn emit_ancestor(
  ty : String,
  parent : String,
  config : TransConfig,
  pkg : String,
  bring : Bool,
) -> String {
  let simple = config.type_name(parent)
  let witness = as_name(simple)
  let trait_ref = qual_trait(parent, config, pkg)
  let parent_ty = qual_type(parent, config, pkg)
  if trait_ref == "" {
    if !bring {
      return ""
    }
    "pub fn " +
    ty +
    "::" +
    witness +
    "(self : " +
    ty +
    ") -> @JniRuntime.JObject {\n  self.obj\n}\n\n"
  } else {
    let impl_txt = "pub impl " +
    trait_ref +
    " for " +
    ty +
    " with " +
    witness +
    "(self) {\n  " +
    parent_ty +
    "::from_jobject(self.obj)\n}\n\n"
    if bring {
      impl_txt +
      "pub extend " +
      ty +
      " with " +
      trait_ref +
      "::{" +
      witness +
      "}\n\n"
    } else {
      impl_txt
    }
  }
}

///|
fn class_trait_name(ty : @JniEncode.JType, config : TransConfig, pkg : String) -> String {
  match ty {
    Object(name) =>
      if name == "java/lang/String" || name == "java/lang/CharSequence" {
        ""
      } else {
        qual_trait(name, config, pkg)
      }
    _ => ""
  }
}

///|
fn emit_rich_field(
  ty : String,
  owner : String,
  field : RichField,
  config : TransConfig,
  pkg : String,
  moons : Array[String],
) -> String {
  let get_name = unique_fn(moons, "get_" + snake(field.name))
  let set_name = unique_fn(moons, "set_" + snake(field.name))
  match field.constant {
    Some(value) =>
      if field.is_static && field.is_final {
        let src = emit_constant(ty + "_" + field.name, field.descriptor, value)
        if src != "" {
          let buf = StringBuilder()
          write_member_docs(buf, field.since, field.removed, field.signature)
          write_docs_link(buf, owner, field.name)
          buf.write_string(src)
          return buf.to_string()
        }
      }
    None => ()
  }
  let buf = StringBuilder()
  let cell = "f_" + snake(ty) + "_" + snake(field.name)
  let static_flag = if field.is_static { "true" } else { "false" }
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
  let ret = field_moon_ty(field.descriptor, field.null_kind, config, pkg, false)
  let access = field_access(field.descriptor)
  let get = if is_object_desc(field.descriptor) {
    if field.is_static { "get_static_obj" } else { "get_obj" }
  } else if field.is_static {
    access.get_static
  } else {
    access.get
  }
  let set = if is_object_desc(field.descriptor) {
    if field.is_static { "set_static_obj" } else { "set_obj" }
  } else if field.is_static {
    access.set_static
  } else {
    access.set
  }
  let self_args = if field.is_static { "()" } else { "(self : " + ty + ")" }
  let recv = if field.is_static { "()" } else { "(self.obj)" }
  let getter_raise = ""
  write_member_docs(buf, field.since, field.removed, field.signature)
  write_docs_link(buf, owner, field.name)
  buf.write_string(
    "pub fn " + ty + "::" + get_name + self_args + " -> " + ret + getter_raise + " {\n",
  )
  if is_object_desc(field.descriptor) {
    buf.write_string("  match " + cell + "." + get + recv + " {\n")
    buf.write_string(object_match(field.descriptor, field.null_kind, config, pkg, "    "))
    buf.write_string("  }\n}\n\n")
  } else {
    buf.write_string("  " + cell + "." + get + recv + "\n}\n\n")
  }
  if needs_probe(field.since, field.removed, config.min_sdk) {
    buf.write_string(
      "pub fn " +
      ty +
      "::" +
      snake(field.name) +
      "_available() -> Bool {\n  @JniRuntime.field_available(b\"" +
      owner +
      "\", b\"" +
      field.name +
      "\", b\"" +
      field.descriptor +
      "\", " +
      static_flag +
      ")\n}\n\n",
    )
  }
  let value_ty = field_moon_ty(field.descriptor, field.null_kind, config, pkg, true)
  let set_self = if field.is_static {
    "(value : " + value_ty + ")"
  } else {
    "(self : " + ty + ", value : " + value_ty + ")"
  }
  buf.write_string("pub fn " + ty + "::" + set_name + set_self + " -> Unit {\n")
  if is_object_desc(field.descriptor) && is_string_desc(field.descriptor, true) {
    buf.write_string("  let held = " + string_hold("value", field.null_kind is Nullable) + "\n")
    let call_recv = if field.is_static { "(Some(held))" } else { "(self.obj, Some(held))" }
    buf.write_string(
      "  " + cell + "." + set + call_recv + "\n  @JniRuntime.keepalive(held)\n}\n\n",
    )
  } else if is_object_desc(field.descriptor) {
    let expr = if field.null_kind is Nullable {
      "match value {\n    None => Some(@JniRuntime.null_object())\n    Some(obj) => Some(obj.as_jobject())\n  }"
    } else {
      "Some(value.as_jobject())"
    }
    let call_recv = if field.is_static { "(" + expr + ")" } else { "(self.obj, " + expr + ")" }
    buf.write_string("  " + cell + "." + set + call_recv + "\n}\n\n")
  } else {
    let call_recv = if field.is_static { "(value)" } else { "(self.obj, value)" }
    buf.write_string("  " + cell + "." + set + call_recv + "\n}\n\n")
  }
  buf.to_string()
}

///|
fn emit_rich_method(
  ty : String,
  meth : RichMethod,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Err(_) => ""
    Ok(desc) =>
      match invoke_for(desc, meth.is_ctor, meth.is_static) {
        None => ""
        Some(invoke) => emit_rich_body(ty, meth, desc, invoke, config, pkg, pnames)
      }
  }
}

///|
fn invoke_for(desc : @JniEncode.MethodDesc, is_ctor : Bool, is_static : Bool) -> String? {
  if is_ctor {
    Some("invoke_new")
  } else {
    invoke_name(desc, false, is_static)
  }
}

///|
fn emit_rich_body(
  ty : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  invoke : String,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  let buf = StringBuilder()
  let cell = "m_" + snake(ty) + "_" + meth.moon_name
  let static_flag = if meth.is_static { "true" } else { "false" }
  let jname = if meth.is_ctor { "<init>" } else { meth.name }
  buf.write_string(
    "let " +
    cell +
    " : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b\"" +
    meth.owner +
    "\", b\"" +
    jname +
    "\", b\"" +
    meth.descriptor +
    "\", " +
    static_flag +
    ")\n",
  )
  let ret = method_ret(ty, meth, desc, config, pkg, pnames)
  let raises = meth.checked_throws.length() > 0 || ret_needs_raise(meth, desc)
  let raise_txt = if raises { " raise @JniRuntime.JniError" } else { "" }
  write_javadoc(buf, pnames.doc(meth.declared, meth.name, meth.descriptor))
  write_member_docs(buf, meth.since, meth.removed, meth.signature)
  write_docs_link(buf, meth.declared, docs_method_anchor(meth.declared, meth.name, desc))
  buf.write_string(
    "pub fn" +
    type_clause(desc, config, pkg) +
    " " +
    ty +
    "::" +
    meth.moon_name +
    "(" +
    render_slots(ty, meth, desc, config, pkg, pnames) +
    ") -> " +
    ret +
    raise_txt +
    " {\n",
  )
  let n = desc.args.length()
  if n == 0 {
    buf.write_string("  let args = @JniRuntime.Args::make(0)\n")
  } else {
    buf.write_string("  let args = " + cell + ".borrow_args(" + n.to_string() + ")\n")
  }
  let mut i = 0
  while i < n {
    write_arg(
      buf,
      desc.args[i],
      effective_param_kind(meth, i, pnames),
      i,
      slot_name(pnames, meth, i),
      config,
      pkg,
    )
    i = i + 1
  }
  let release = if n == 0 { "" } else { "  " + cell + ".release_args()\n" }
  write_call(buf, cell, meth, desc, invoke, ty, config, pkg, pnames, release, raises)
  buf.write_string("}\n")
  if needs_probe(meth.since, meth.removed, config.min_sdk) {
    buf.write_string(
      "pub fn " +
      ty +
      "::" +
      meth.moon_name +
      "_available() -> Bool {\n  @JniRuntime.member_available(b\"" +
      meth.owner +
      "\", b\"" +
      jname +
      "\", b\"" +
      meth.descriptor +
      "\", " +
      static_flag +
      ")\n}\n",
    )
  }
  buf.write_string("\n")
  buf.to_string()
}

///|
fn needs_probe(since : Int, removed : Int, min_sdk : Int) -> Bool {
  removed != 0 || since > min_sdk
}

///|
fn kind_of_src(n : Int) -> NullKind {
  if n == 1 {
    NonNull
  } else if n == 2 {
    Nullable
  } else {
    Unknown
  }
}

///|
fn ret_kind(meth : RichMethod, config : TransConfig, pnames : ParamIndex) -> NullKind {
  if config.forces_nonnull(meth.declared, meth.name, meth.descriptor) ||
    config.forces_nonnull(meth.owner, meth.name, meth.descriptor) {
    return NonNull
  }
  if !(meth.ret_null is Unknown) {
    return meth.ret_null
  }
  match pnames.source_null(meth.declared, meth.name, meth.descriptor) {
    Some(kinds) =>
      if kinds.length() > 0 {
        kind_of_src(kinds[0])
      } else {
        Unknown
      }
    None => Unknown
  }
}

///|
fn effective_param_kind(meth : RichMethod, index : Int, pnames : ParamIndex) -> NullKind {
  let base = param_kind(meth, index)
  if !(base is Unknown) {
    return base
  }
  match pnames.source_null(meth.declared, meth.name, meth.descriptor) {
    Some(kinds) =>
      if index + 1 < kinds.length() {
        kind_of_src(kinds[index + 1])
      } else {
        Unknown
      }
    None => Unknown
  }
}

///|
fn ret_needs_raise(meth : RichMethod, desc : @JniEncode.MethodDesc) -> Bool {
  ignore(meth)
  ignore(desc)
  false
}

///|
fn method_ret(
  ty : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  if meth.is_ctor {
    ty
  } else {
    typed_of(desc.ret, ret_kind(meth, config, pnames), config, pkg, false)
  }
}

///|
fn render_slots(
  ty : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  let buf = StringBuilder()
  let mut comma = false
  if !(meth.is_ctor || meth.is_static) {
    buf.write_string("self : " + ty)
    comma = true
  }
  let mut i = 0
  while i < desc.args.length() {
    if comma {
      buf.write_string(", ")
    }
    let label = slot_name(pnames, meth, i)
    let slot = param_slot(desc, i, effective_param_kind(meth, i, pnames), config, pkg)
    buf.write_string(label + " : " + slot)
    comma = true
    i = i + 1
  }
  buf.to_string()
}

///|
fn param_kind(meth : RichMethod, index : Int) -> NullKind {
  if index >= 0 && index < meth.param_null.length() {
    meth.param_null[index]
  } else {
    Unknown
  }
}

///|
fn typed_of(
  ty : @JniEncode.JType,
  kind : NullKind,
  config : TransConfig,
  pkg : String,
  is_param : Bool,
) -> String {
  let base = match ty {
    Void => "Unit"
    Boolean => "Bool"
    Byte => "Byte"
    Char => "UInt16"
    Short => "Int16"
    Int => "Int"
    Long => "Int64"
    Float => "Float"
    Double => "Double"
    Array(inner) => array_type_of(inner, config, pkg)
    Object(name) =>
      if name == "java/lang/String" {
        "String"
      } else if is_param && name == "java/lang/CharSequence" {
        "String"
      } else {
        qual_type(name, config, pkg)
      }
  }
  let optional = match ty {
    Object(_) | Array(_) =>
      if is_param {
        kind is Nullable
      } else {
        !(kind is NonNull)
      }
    _ => false
  }
  if optional {
    base + "?"
  } else {
    base
  }
}

///|
fn write_arg(
  buf : StringBuilder,
  ty : @JniEncode.JType,
  kind : NullKind,
  index : Int,
  arg : String,
  config : TransConfig,
  pkg : String,
) -> Unit {
  match ty {
    Object(name) =>
      if name == "java/lang/CharSequence" {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + arg + ".to_char_sequence()\n")
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      } else if name == "java/lang/String" {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + string_hold(arg, kind is Nullable) + "\n")
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      } else if class_trait_name(ty, config, pkg) != "" {
        let call = as_name(config.type_name(name))
        let held = "held" + index.to_string()
        if kind is Nullable {
          buf.write_string(
            "  let " +
            held +
            " = match " +
            arg +
            " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj." +
            call +
            "().as_jobject()\n  }\n",
          )
        } else {
          buf.write_string(
            "  let " + held + " = " + arg + "." + call + "().as_jobject()\n",
          )
        }
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      } else if kind is Nullable {
        let held = "held" + index.to_string()
        buf.write_string(
          "  let " +
          held +
          " = match " +
          arg +
          " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj.as_jobject()\n  }\n",
        )
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      } else {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + arg + ".as_jobject()\n")
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      }
    Array(_) =>
      if kind is Nullable {
        let held = "held" + index.to_string()
        buf.write_string(
          "  let " +
          held +
          " = match " +
          arg +
          " {\n    None => @JniRuntime.null_object()\n    Some(arr) => arr.as_jobject()\n  }\n",
        )
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      } else {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + arg + ".as_jobject()\n")
        buf.write_string("  args.set_obj(" + index.to_string() + ", " + held + ")\n")
      }
    _ =>
      match setter_name(ty) {
        None => ()
        Some(setter) =>
          buf.write_string("  args." + setter + "(" + index.to_string() + ", " + arg + ")\n")
      }
  }
}

///|
fn string_hold(expr : String, nullable : Bool) -> String {
  if nullable {
    "match " +
    expr +
    " {\n    None => @JniRuntime.null_object()\n    Some(text) =>\n      match @JniRuntime.jstring(text) {\n        None => @JniRuntime.null_object()\n        Some(obj) => obj\n      }\n  }"
  } else {
    "match @JniRuntime.jstring(" +
    expr +
    ") {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj\n  }"
  }
}

///|
fn write_call(
  buf : StringBuilder,
  cell : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  invoke : String,
  ty : String,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
  release : String,
  raises : Bool,
) -> Unit {
  if meth.is_ctor {
    buf.write_string("  let made = " + cell + ".invoke_new(args)\n")
    buf.write_string(release)
    ignore_holds(buf, desc, meth, pnames)
    if meth.checked_throws.length() > 0 {
      buf.write_string("  match made {\n")
      buf.write_string("    Some(obj) => " + ty + "::from_jobject(obj)\n")
      buf.write_string("    None => { @JniRuntime.check_jni()\n")
      buf.write_string("      raise @JniRuntime.Missing }\n")
      buf.write_string("  }\n")
    } else {
      buf.write_string("  match made {\n")
      buf.write_string("    Some(obj) => " + ty + "::from_jobject(obj)\n")
      buf.write_string("    None => {\n      @JniRuntime.abort_null()\n")
      buf.write_string("      " + ty + "::from_jobject(@JniRuntime.null_object())\n    }\n")
      buf.write_string("  }\n")
    }
  } else {
    let recv = if meth.is_static { "(args)" } else { "(self.obj, args)" }
    let obj_ret = match desc.ret {
      Object(_) | Array(_) => true
      _ => false
    }
    if obj_ret {
      buf.write_string("  let value = " + cell + "." + invoke + recv + "\n")
      buf.write_string(release)
      ignore_holds(buf, desc, meth, pnames)
      if meth.checked_throws.length() > 0 {
        buf.write_string("  @JniRuntime.check_jni()\n")
      }
      buf.write_string("  match value {\n")
      buf.write_string(
        object_match(meth.descriptor_ret(desc), ret_kind(meth, config, pnames), config, pkg, "    "),
      )
      buf.write_string("  }\n")
    } else {
      let is_void = match desc.ret {
        Void => true
        _ => false
      }
      if is_void {
        buf.write_string("  " + cell + "." + invoke + recv + "\n")
        buf.write_string(release)
        ignore_holds(buf, desc, meth, pnames)
        if raises {
          buf.write_string("  @JniRuntime.check_jni()\n")
        }
      } else {
        buf.write_string("  let value = " + cell + "." + invoke + recv + "\n")
        buf.write_string(release)
        ignore_holds(buf, desc, meth, pnames)
        if raises {
          buf.write_string("  @JniRuntime.check_jni()\n")
        }
        buf.write_string("  value\n")
      }
    }
  }
}

///|
fn RichMethod::descriptor_ret(self : RichMethod, desc : @JniEncode.MethodDesc) -> String {
  ignore(self)
  type_desc(desc.ret)
}

///|
fn object_match(
  descriptor : String,
  kind : NullKind,
  config : TransConfig,
  pkg : String,
  indent : String,
) -> String {
  let nonnull = kind is NonNull
  if starts_with(descriptor, "[") {
    let moon = match @JniEncode.JType::parse(descriptor) {
      Ok(Array(inner)) => array_type_of(inner, config, pkg)
      _ => "@JniRuntime.JObject"
    }
    let ctor = if moon.contains("[") {
      "@JniRuntime.JObjectArray::from_jobject(obj)"
    } else {
      moon + "::from_jobject(obj)"
    }
    let dead = if moon.contains("[") {
      "@JniRuntime.JObjectArray::from_jobject(@JniRuntime.null_object())"
    } else {
      moon + "::from_jobject(@JniRuntime.null_object())"
    }
    if nonnull {
      indent +
      "None => {\n" +
      indent +
      "  @JniRuntime.abort_null()\n" +
      indent +
      "  " +
      dead +
      "\n" +
      indent +
      "}\n" +
      indent +
      "Some(obj) => " +
      ctor +
      "\n"
    } else {
      indent + "None => None\n" + indent + "Some(obj) => Some(" + ctor + ")\n"
    }
  } else if is_string_desc(descriptor, false) && !is_char_seq(descriptor) {
    if nonnull {
      indent +
      "None => {\n" +
      indent +
      "  @JniRuntime.abort_null()\n" +
      indent +
      "  \"\"\n" +
      indent +
      "}\n" +
      indent +
      "Some(obj) => obj.as_string()\n"
    } else {
      indent + "None => None\n" + indent + "Some(obj) => Some(obj.as_string())\n"
    }
  } else {
    let moon = object_moon(descriptor, config, pkg)
    if nonnull {
      indent +
      "None => {\n" +
      indent +
      "  @JniRuntime.abort_null()\n" +
      indent +
      "  " +
      moon +
      "::from_jobject(@JniRuntime.null_object())\n" +
      indent +
      "}\n" +
      indent +
      "Some(obj) => " +
      moon +
      "::from_jobject(obj)\n"
    } else {
      indent + "None => None\n" + indent + "Some(obj) => Some(" + moon + "::from_jobject(obj))\n"
    }
  }
}

///|
fn object_moon(descriptor : String, config : TransConfig, pkg : String) -> String {
  if starts_with(descriptor, "L") && ends_with(descriptor, ";") {
    let chars = descriptor.to_array()
    let buf = StringBuilder()
    let mut i = 1
    while i < chars.length() - 1 {
      buf.write_char(chars[i])
      i = i + 1
    }
    qual_type(buf.to_string(), config, pkg)
  } else {
    "@JniRuntime.JObject"
  }
}

///|
fn is_object_desc(descriptor : String) -> Bool {
  starts_with(descriptor, "L") || starts_with(descriptor, "[")
}

///|
fn is_string_desc(descriptor : String, as_param : Bool) -> Bool {
  descriptor == "Ljava/lang/String;" || (as_param && descriptor == "Ljava/lang/CharSequence;")
}

///|
fn is_char_seq(descriptor : String) -> Bool {
  descriptor == "Ljava/lang/CharSequence;"
}

///|
fn field_moon_ty(
  descriptor : String,
  kind : NullKind,
  config : TransConfig,
  pkg : String,
  is_param : Bool,
) -> String {
  match @JniEncode.JType::parse(descriptor) {
    Err(_) => "Int"
    Ok(ty) => typed_of(ty, kind, config, pkg, is_param)
  }
}

///|
fn ignore_holds(
  buf : StringBuilder,
  desc : @JniEncode.MethodDesc,
  meth : RichMethod,
  pnames : ParamIndex,
) -> Unit {
  ignore(meth)
  ignore(pnames)
  let mut i = 0
  while i < desc.args.length() {
    let hold = match desc.args[i] {
      Object(_) | Array(_) => true
      _ => false
    }
    if hold {
      buf.write_string("  @JniRuntime.keepalive(held" + i.to_string() + ")\n")
    }
    i = i + 1
  }
}

///|
fn write_javadoc(buf : StringBuilder, doc : String) -> Unit {
  if doc != "" {
    buf.write_string("/// " + doc + "\n")
  }
}

///|
/// `/// Docs: <https://developer.android.com/reference/...>` for a class, or a
/// member when `anchor` is not empty. The same page hosts the Android SDK,
/// `java.*`, and Play Billing references.
fn write_docs_link(buf : StringBuilder, binary : String, anchor : String) -> Unit {
  buf.write_string("/// Docs: <https://developer.android.com/reference/")
  for c in binary {
    buf.write_char(if c == '$' { '.' } else { c })
  }
  if anchor != "" {
    buf.write_char('#')
    buf.write_string(anchor)
  }
  buf.write_string(">\n")
}

///|
/// Javadoc anchor of a method or constructor: `putExtra(java.lang.String,%20int)`.
fn docs_method_anchor(binary : String, name : String, desc : @JniEncode.MethodDesc) -> String {
  let buf = StringBuilder()
  if name == "<init>" {
    let mut start = 0
    let chars = binary.to_array()
    for i, c in chars {
      if c == '/' || c == '$' {
        start = i + 1
      }
    }
    for i in start..<chars.length() {
      buf.write_char(chars[i])
    }
  } else {
    buf.write_string(name)
  }
  buf.write_char('(')
  for i, arg in desc.args {
    if i > 0 {
      buf.write_string(",%20")
    }
    write_java_source_type(buf, arg)
  }
  buf.write_char(')')
  buf.to_string()
}

///|
fn write_java_source_type(buf : StringBuilder, ty : @JniEncode.JType) -> Unit {
  match ty {
    Boolean => buf.write_string("boolean")
    Byte => buf.write_string("byte")
    Char => buf.write_string("char")
    Short => buf.write_string("short")
    Int => buf.write_string("int")
    Long => buf.write_string("long")
    Float => buf.write_string("float")
    Double => buf.write_string("double")
    Void => buf.write_string("void")
    Object(name) =>
      for c in name {
        buf.write_char(if c == '/' || c == '$' { '.' } else { c })
      }
    Array(inner) => {
      write_java_source_type(buf, inner)
      buf.write_string("[]")
    }
  }
}

///|
fn write_member_docs(buf : StringBuilder, since : Int, removed : Int, signature : String) -> Unit {
  if since > 0 {
    buf.write_string("/// since: " + since.to_string() + "\n")
  }
  if removed > 0 {
    buf.write_string("/// removed: " + removed.to_string() + "\n")
  }
  if signature != "" {
    buf.write_string("/// signature: " + signature + "\n")
  }
}

///|
fn sort_rich(methods : Array[RichMethod]) -> Array[RichMethod] {
  let out = methods
  let mut i = 1
  while i < out.length() {
    let key = out[i]
    let mut j = i
    while j > 0 && rich_before(key, out[j - 1]) {
      out[j] = out[j - 1]
      j = j - 1
    }
    out[j] = key
    i = i + 1
  }
  out
}

///|
fn rich_before(a : RichMethod, b : RichMethod) -> Bool {
  let name = str_cmp(a.moon_name, b.moon_name)
  if name != 0 {
    name < 0
  } else {
    str_cmp(a.descriptor, b.descriptor) < 0
  }
}

///|
fn sort_fields(fields : Array[RichField]) -> Array[RichField] {
  let out = fields
  let mut i = 1
  while i < out.length() {
    let key = out[i]
    let mut j = i
    while j > 0 && str_cmp(key.name, out[j - 1].name) < 0 {
      out[j] = out[j - 1]
      j = j - 1
    }
    out[j] = key
    i = i + 1
  }
  out
}

///|
fn sort_strings(items : Array[String]) -> Unit {
  let mut i = 1
  while i < items.length() {
    let key = items[i]
    let mut j = i
    while j > 0 && str_cmp(key, items[j - 1]) < 0 {
      items[j] = items[j - 1]
      j = j - 1
    }
    items[j] = key
    i = i + 1
  }
}

///|
fn type_desc(ty : @JniEncode.JType) -> String {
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
    Array(inner) => "[" + type_desc(inner)
  }
}

///|
fn array_type_of(inner : @JniEncode.JType, config : TransConfig, pkg : String) -> String {
  match inner {
    Boolean => "@JniRuntime.JBooleanArray"
    Byte => "@JniRuntime.JByteArray"
    Char => "@JniRuntime.JCharArray"
    Short => "@JniRuntime.JShortArray"
    Int => "@JniRuntime.JIntArray"
    Long => "@JniRuntime.JLongArray"
    Float => "@JniRuntime.JFloatArray"
    Double => "@JniRuntime.JDoubleArray"
    Object(name) => "@JniRuntime.JObjectArray[" + qual_type(name, config, pkg) + "]"
    Array(nested) => "@JniRuntime.JObjectArray[" + array_type_of(nested, config, pkg) + "]"
    Void => "@JniRuntime.JObject"
  }
}

///|
fn is_seq_type(ty : @JniEncode.JType) -> Bool {
  match ty {
    Object(name) => name == "java/lang/CharSequence"
    _ => false
  }
}

///|
fn seq_bound(pkg : String) -> String {
  if pkg == "java/lang" {
    "ToCharSequence"
  } else {
    "@JavaLang.ToCharSequence"
  }
}

///|
fn slot_is_generic(ty : @JniEncode.JType, config : TransConfig, pkg : String) -> Bool {
  is_seq_type(ty) || class_trait_name(ty, config, pkg) != ""
}

///|
fn generic_total(desc : @JniEncode.MethodDesc, config : TransConfig, pkg : String) -> Int {
  let mut n = 0
  let mut i = 0
  while i < desc.args.length() {
    if slot_is_generic(desc.args[i], config, pkg) {
      n = n + 1
    }
    i = i + 1
  }
  n
}

///|
fn generic_var(
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  index : Int,
) -> String {
  if generic_total(desc, config, pkg) <= 1 {
    "T"
  } else {
    "T" + index.to_string()
  }
}

///|
fn param_slot(
  desc : @JniEncode.MethodDesc,
  index : Int,
  kind : NullKind,
  config : TransConfig,
  pkg : String,
) -> String {
  let ty = desc.args[index]
  if !slot_is_generic(ty, config, pkg) {
    return typed_of(ty, kind, config, pkg, true)
  }
  let name = generic_var(desc, config, pkg, index)
  if is_seq_type(ty) || !(kind is Nullable) {
    name
  } else {
    name + "?"
  }
}

///|
fn type_clause(desc : @JniEncode.MethodDesc, config : TransConfig, pkg : String) -> String {
  if generic_total(desc, config, pkg) == 0 {
    return ""
  }
  let buf = StringBuilder()
  buf.write_char('[')
  let mut i = 0
  let mut seen = 0
  while i < desc.args.length() {
    if slot_is_generic(desc.args[i], config, pkg) {
      if seen > 0 {
        buf.write_string(", ")
      }
      let bound = if is_seq_type(desc.args[i]) {
        seq_bound(pkg)
      } else {
        class_trait_name(desc.args[i], config, pkg)
      }
      buf.write_string(generic_var(desc, config, pkg, i) + " : " + bound)
      seen = seen + 1
    }
    i = i + 1
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn slot_name(pnames : ParamIndex, meth : RichMethod, index : Int) -> String {
  let raw = match pnames.lookup(meth.declared, meth.name, meth.descriptor) {
    Some(names) =>
      if index >= 0 && index < names.length() && names[index] != "" {
        names[index]
      } else {
        "arg" + index.to_string()
      }
    None => "arg" + index.to_string()
  }
  if is_moon_keyword(raw) { raw + "_" } else { raw }
}