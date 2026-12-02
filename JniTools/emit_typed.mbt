///|
/// §3.6 wrapper. Sorted. `None` from `resolve_class` (skip list, missing) emits nothing.
pub fn emit_typed(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
) -> String {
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
  emit_resolved(
    index,
    api,
    binary,
    config,
    ParamIndex::empty(),
    true,
    java_names,
  )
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
  set_gen_index(index)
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
      emit_ir(filtered, config, pnames, false, [], include_tap=!has_tap_on(ir)) +
      emit_forwards(index, api, ir, config, pnames) +
      emit_iteration(ir, config) +
      emit_sam(ir, config, pnames) +
      emit_subclass(ir, config)
    }
  }
}

///|
/// The `[subclass]` stub of `binary`, if configured.
pub fn subclass_spec_for(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
) -> StubSpec? {
  if !config.has_subclass(binary) {
    return None
  }
  match resolve_class(index, api, binary, config) {
    None => None
    Some(ir) => subclass_spec(ir, config)
  }
}

///|
fn parent_moon_name(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  meth : RichMethod,
) -> String {
  cached_moon_name(
    index,
    api,
    config,
    meth.declared,
    meth.name,
    meth.descriptor,
  )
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
    let own_vars = class_vars(ir.binary)
    let (_, full) = gen_parts(ir.binary, ir.moon_name)
    let w = if own_vars.contains("T") { "W" } else { "T" }
    let extra = if own_vars.length() == 0 {
      ""
    } else {
      ", " + own_vars.join(", ")
    }
    buf.write_string(
      "pub fn[" +
      w +
      " : @JniRuntime.JavaObject" +
      extra +
      "] " +
      ir.moon_name +
      "::cast(obj : " +
      w +
      ") -> " +
      full +
      "? {\n  @JniRuntime.cast(obj.as_jobject())\n}\n\n",
    )
    used.push("cast")
  }
  i = 0
  // An ancestor with this class's simple name (`androidx.core.app.AppComponentFactory`
  // extends `android.app.AppComponentFactory`) shares its `as_x` witness: a
  // forward through it would call itself. `[rename]` one of the two.
  let own_as = as_name(ir.moon_name)
  let clashing : Array[String] = []
  while i < ir.ancestors.length() {
    let witness = as_name(config.type_name(ir.ancestors[i]))
    if witness == own_as {
      clashing.push(ir.ancestors[i])
      println(
        "warn same-name ancestor " +
        ir.binary +
        " " +
        ir.ancestors[i] +
        " (add a [rename])",
      )
    }
    used.push(witness)
    i = i + 1
  }
  i = 0
  while i < ir.methods.length() {
    let meth = ir.methods[i]
    if meth.declared != ir.binary &&
      !meth.is_static &&
      !meth.is_ctor &&
      !clashing.contains(meth.declared) &&
      tier_rank(binary_package(meth.declared), config) >= 0 &&
      qual_trait(meth.declared, config, pkg) != "" {
      let call_name = parent_moon_name(index, api, config, meth)
      if call_name != "" &&
        !list_has(used, call_name) &&
        forward_visible(meth, config, pkg, pnames) {
        buf.write_string(
          emit_forward(
            ir.moon_name,
            ir.binary,
            call_name,
            meth,
            config,
            pkg,
            pnames,
          ),
        )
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
fn emit_iteration(ir : ClassIr, config : TransConfig) -> String {
  let is_a = fn(binary : String) {
    ir.binary == binary || list_has(ir.ancestors, binary)
  }
  let taken = fn(name : String) {
    for meth in ir.methods {
      if meth.moon_name == name {
        return true
      }
    }
    false
  }
  let ty = ir.moon_name
  let pkg = binary_package(ir.binary)
  let (clause_vars, full) = gen_parts(ir.binary, ty)
  ignore(clause_vars)
  let own_moon = class_vars(ir.binary)
  // Element type of a generic supertype variable, seen from this class.
  let elem = fn(sup : String, var_index : Int32) -> Bound {
    let vars = class_gen(sup).tparams
    if var_index >= vars.length() {
      return bound_erased()
    }
    let env = inherited_env(ir.binary, sup, config, pkg)
    match env.get(vars[var_index]) {
      Some(b) => b
      None => bound_erased()
    }
  }
  let clause_for = fn(bounds : Array[Bound]) -> String {
    if own_moon.length() == 0 {
      return ""
    }
    let parts = own_moon.map(v => {
      if bounds.iter().any(b => b.moon_var == Some(v)) {
        v + " : @JniRuntime.JavaObject"
      } else {
        v
      }
    })
    "[" + parts.join(", ") + "]"
  }
  let conv = fn(b : Bound) -> String {
    if b.path == "@JniRuntime.JObject" {
      ""
    } else {
      ".map(fn(o) {\n    match o {\n      None => None\n      Some(x) => Some(" +
      b.path +
      "::from_jobject(x))\n    }\n  })"
    }
  }
  let buf = StringBuilder()
  let one = if is_a("java/lang/Iterable") {
    Some(
      (
        "java/lang/Iterable", "java.lang.Iterable", "java_iterable_iter", "Calls `iterator()` once, then",
      ),
    )
  } else if is_a("java/util/Iterator") {
    Some(
      (
        "java/util/Iterator", "java.util.Iterator", "java_iterator_iter", "Consumes this iterator:",
      ),
    )
  } else if is_a("java/util/Enumeration") {
    Some(
      (
        "java/util/Enumeration", "java.util.Enumeration", "java_enumeration_iter",
        "Consumes this enumeration:",
      ),
    )
  } else {
    None
  }
  match one {
    Some((sup, java, helper, lead)) if !taken("iter") => {
      let b = elem(sup, 0)
      buf.write_string("/// Iterate this `" + java + "` with MoonBit `Iter`.\n")
      buf.write_string(
        "/// " + lead + " one JNI call per `hasNext`/`next`. Elements are\n",
      )
      buf.write_string("/// `" + b.ty + "?` (`None` for Java `null`).\n")
      buf.write_string(
        "pub fn" +
        clause_for([b]) +
        " " +
        ty +
        "::iter(self : " +
        full +
        ") -> Iter[" +
        b.ty +
        "?] {\n  @JniRuntime." +
        helper +
        "(self.0)" +
        conv(b) +
        "\n}\n\n",
      )
    }
    _ => ()
  }
  if is_a("java/util/Map") && !taken("iter2") {
    let k = elem("java/util/Map", 0)
    let v = elem("java/util/Map", 1)
    let body = if k.path == "@JniRuntime.JObject" &&
      v.path == "@JniRuntime.JObject" {
      "@JniRuntime.java_map_iter2(self.0)"
    } else {
      let kc = if k.path == "@JniRuntime.JObject" {
        "p.0"
      } else {
        "p.0.map(" + k.path + "::from_jobject)"
      }
      let vc = if v.path == "@JniRuntime.JObject" {
        "p.1"
      } else {
        "p.1.map(" + v.path + "::from_jobject)"
      }
      "Iter2(\n    @JniRuntime.java_map_iter2(self.0).iter().map(fn(p) { (" +
      kc +
      ", " +
      vc +
      ") }),\n  )"
    }
    buf.write_string(
      "/// Iterate this `java.util.Map` as key/value pairs (`for k, v in map`),\n",
    )
    buf.write_string("/// through `entrySet()`.\n")
    buf.write_string(
      "pub fn" +
      clause_for([k, v]) +
      " " +
      ty +
      "::iter2(self : " +
      full +
      ") -> Iter2[" +
      k.ty +
      "?, " +
      v.ty +
      "?] {\n  " +
      body +
      "\n}\n\n",
    )
  }
  buf.to_string()
}

///|
/// All abstract non-static, non-constructor, non-`Object` methods of `ir` across
/// its interface hierarchy (ignoring Java 8 `default` methods and deduping by
/// `name + descriptor`). Returns empty for non-interfaces.
pub fn interface_abstract_methods(ir : ClassIr) -> Array[RichMethod] {
  if (ir.access & 0x0200) == 0 {
    return []
  }
  let concrete : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if !meth.is_static && !meth.is_ctor && (meth.access & 0x0400) == 0 {
      concrete.set(meth.name + meth.descriptor, true)
    }
  }
  let abstracts : Array[RichMethod] = []
  let seen : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if meth.is_static || meth.is_ctor || (meth.access & 0x0400) == 0 {
      continue
    }
    if object_method(meth) {
      continue
    }
    let sig = meth.name + meth.descriptor
    if concrete.contains(sig) {
      continue
    }
    match seen.get(sig) {
      None => {
        seen.set(sig, abstracts.length())
        abstracts.push(meth)
      }
      Some(idx) => if meth.declared == ir.binary { abstracts[idx] = meth }
    }
  }
  abstracts
}

///|
/// The single abstract method of `ir` if `ir` is an interface with a unique
/// non-static, non-constructor, non-`Object` abstract method across its hierarchy
/// (ignoring Java 8 `default` methods and deduping by `name + descriptor`).
pub fn sam_abstract_method(ir : ClassIr) -> RichMethod? {
  let abstracts = interface_abstract_methods(ir)
  if abstracts.length() == 1 {
    Some(abstracts[0])
  } else {
    None
  }
}

///|
fn emit_sam(ir : ClassIr, config : TransConfig, pnames : ParamIndex) -> String {
  let abstracts = interface_abstract_methods(ir)
  if abstracts.length() == 0 {
    return ""
  }
  let pkg = binary_package(ir.binary)
  if abstracts.length() == 1 {
    let meth = abstracts[0]
    match @JniEncode.MethodDesc::parse(meth.descriptor) {
      Err(_) => ""
      Ok(desc) => emit_sam_method(ir, meth, desc, config, pkg, pnames)
    }
  } else if abstracts.length() <= 16 {
    emit_multi_interface(ir, abstracts, config, pkg, pnames)
  } else {
    ""
  }
}

///|
fn sam_default_ret_expr(ret : @JniEncode.JType) -> String {
  match ret {
    Void | Object(_) | Array(_) => "None"
    Boolean => "Some(@JniRuntime.box_bool(false))"
    Byte => "Some(@JniRuntime.box_byte(b'\\x00'))"
    Char => "Some(@JniRuntime.box_char((0 : UInt16)))"
    Short => "Some(@JniRuntime.box_short((0 : Int16)))"
    Int => "Some(@JniRuntime.box_int(0))"
    Long => "Some(@JniRuntime.box_long(0L))"
    Float => "Some(@JniRuntime.box_float((0.0 : Float)))"
    Double => "Some(@JniRuntime.box_double(0.0))"
  }
}

///|
fn emit_multi_interface(
  ir : ClassIr,
  abstracts : Array[RichMethod],
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  let bounded : Array[String] = []
  let param_decls : Array[String] = []
  let branches : Array[(String, String)] = []
  let used_pnames : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([],
  )
  let mut uses_args = false
  for meth in abstracts {
    let desc = match @JniEncode.MethodDesc::parse(meth.descriptor) {
      Err(_) => return ""
      Ok(d) => d
    }
    let env = inherited_env(ir.binary, meth.declared, config, pkg)
    let gen_sig = match parse_method_sig(meth.signature) {
      Some(g) if g.tparams.length() == 0 &&
        g.args.length() == desc.args.length() => Some(g)
      _ => None
    }
    let rk = ret_kind(meth, config, pnames)
    let ret_vb = match gen_sig {
      Some(g) => sam_bound(g.ret, env)
      None => None
    }
    let is_opt = match desc.ret {
      Void => true
      _ if ret_vb is Some(_) => !(rk is NonNull)
      Object(_) | Array(_) => !(rk is NonNull)
      _ => true
    }
    let indent = if is_opt { "          " } else { "      " }
    let arg_types : Array[String] = []
    let extracts = StringBuilder()
    let call_args : Array[String] = []
    for i, arg in desc.args {
      let kind = effective_param_kind(meth, i, pnames)
      let vb = match gen_sig {
        Some(g) => sam_bound(g.args[i], env)
        None => None
      }
      let idx = i.to_string()
      let avar = "__a" + idx
      call_args.push(avar)
      match vb {
        Some(b) => {
          let opt = !(kind is NonNull)
          let aty = if opt { b.ty + "?" } else { b.ty }
          if aty.contains("@JniRuntime.JObject") {
            return ""
          }
          match b.moon_var {
            Some(mv) => bounded.push(mv)
            None => ()
          }
          arg_types.push(aty)
          extracts.write_string(
            indent +
            "let " +
            avar +
            " : " +
            aty +
            " = match __args[" +
            idx +
            "] {\n" +
            object_match_as(b.path, kind, indent + "  ") +
            indent +
            "}\n",
          )
        }
        None =>
          match arg {
            Void => return ""
            Object(_) | Array(_) => {
              let arg_desc = jtype_desc(arg)
              let aty = field_moon_ty(arg_desc, kind, config, pkg, false)
              if aty.contains("@JniRuntime.JObject") {
                return ""
              }
              arg_types.push(aty)
              extracts.write_string(
                indent +
                "let " +
                avar +
                " : " +
                aty +
                " = match __args[" +
                idx +
                "] {\n" +
                object_match(arg_desc, kind, config, pkg, indent + "  ") +
                indent +
                "}\n",
              )
            }
            prim => {
              let uname = unbox_name(prim)
              if uname == "" {
                return ""
              }
              let aty = typed_of(prim, Unknown, config, pkg, false)
              arg_types.push(aty)
              extracts.write_string(
                indent +
                "let " +
                avar +
                " = @JniRuntime.unbox_" +
                uname +
                "(__args[" +
                idx +
                "])\n",
              )
            }
          }
      }
    }
    if arg_types.length() > 0 {
      uses_args = true
    }
    let base_p = if is_moon_keyword(meth.moon_name) ||
      meth.moon_name.has_prefix("__") ||
      meth.moon_name == "_args" ||
      meth.moon_name == "self" {
      meth.moon_name + "_"
    } else {
      meth.moon_name
    }
    let pname = match used_pnames.get(base_p) {
      None => {
        used_pnames.set(base_p, 1)
        base_p
      }
      Some(n) => {
        let next = n + 1
        used_pnames.set(base_p, next)
        base_p + "_" + next.to_string()
      }
    }
    let callee = if is_opt { "__cb" } else { pname }
    let call_expr = callee + "(" + call_args.join(", ") + ")"
    let (ret_ty, call_lines) = match desc.ret {
      Void => ("Unit", indent + call_expr + "\n" + indent + "None\n")
      _ if ret_vb is Some(b) => {
        let opt = !(rk is NonNull)
        let rty = if opt { b.ty + "?" } else { b.ty }
        if rty.contains("@JniRuntime.JObject") {
          return ""
        }
        match b.moon_var {
          Some(mv) => bounded.push(mv)
          None => ()
        }
        let body = if opt {
          indent +
          "match " +
          call_expr +
          " {\n" +
          indent +
          "  None => None\n" +
          indent +
          "  Some(__v) => Some(__v.as_jobject())\n" +
          indent +
          "}\n"
        } else {
          indent + "Some(" + call_expr + ".as_jobject())\n"
        }
        (rty, body)
      }
      Object(name) if name == "java/lang/String" => {
        let opt = !(rk is NonNull)
        let rty = if opt { "String?" } else { "String" }
        let body = if opt {
          indent +
          "match " +
          call_expr +
          " {\n" +
          indent +
          "  None => None\n" +
          indent +
          "  Some(__s) => @JniRuntime.jstring(__s)\n" +
          indent +
          "}\n"
        } else {
          indent + "@JniRuntime.jstring(" + call_expr + ")\n"
        }
        (rty, body)
      }
      Object(_) | Array(_) => {
        let opt = !(rk is NonNull)
        let ret_desc = jtype_desc(desc.ret)
        let rty = field_moon_ty(ret_desc, rk, config, pkg, false)
        if rty.contains("@JniRuntime.JObject") {
          return ""
        }
        let body = if opt {
          indent +
          "match " +
          call_expr +
          " {\n" +
          indent +
          "  None => None\n" +
          indent +
          "  Some(__v) => Some(__v.as_jobject())\n" +
          indent +
          "}\n"
        } else {
          indent + "Some(" + call_expr + ".as_jobject())\n"
        }
        (rty, body)
      }
      prim => {
        let uname = unbox_name(prim)
        if uname == "" {
          return ""
        }
        let rty = typed_of(prim, Unknown, config, pkg, false)
        (
          rty,
          indent + "Some(@JniRuntime.box_" + uname + "(" + call_expr + "))\n",
        )
      }
    }
    let sig_suffix = if is_opt { "? : (" } else { "~ : (" }
    param_decls.push(
      pname + sig_suffix + arg_types.join(", ") + ") -> " + ret_ty + " raise?",
    )
    let cond = if arg_types.length() == 0 {
      "__sig == \"" + meth.name + meth.descriptor + "\""
    } else {
      "__sig == \"" +
      meth.name +
      meth.descriptor +
      "\" && __args.length() >= " +
      arg_types.length().to_string()
    }
    let body = if is_opt {
      "      match " +
      pname +
      " {\n        None => " +
      sam_default_ret_expr(desc.ret) +
      "\n        Some(__cb) => {\n" +
      extracts.to_string() +
      call_lines +
      "        }\n      }\n"
    } else {
      extracts.to_string() + call_lines
    }
    branches.push((cond, body))
  }
  let own_moon = class_vars(ir.binary)
  let (_, full) = gen_parts(ir.binary, ir.moon_name)
  let clause = if own_moon.length() == 0 {
    ""
  } else {
    "[" +
    own_moon
    .map(v => {
      if bounded.contains(v) {
        v + " : @JniRuntime.JavaObject"
      } else {
        v
      }
    })
    .join(", ") +
    "]"
  }
  let fname = if ir.methods.iter().any(m => m.moon_name == "implement") {
    "implement_proxy"
  } else {
    "implement"
  }
  let arg_name = if uses_args { "__args" } else { "_args" }
  let buf = StringBuilder()
  buf.write_string(
    "///|\n/// Proxy implementing `" + dotted(ir.binary) + "`.\n",
  )
  buf.write_string("pub fn" + clause + " " + ir.moon_name + "::" + fname + "(")
  buf.write_string(param_decls.join(", "))
  buf.write_string(") -> " + full + " raise @JniRuntime.JniError {\n")
  buf.write_string(
    "  let __proxy = @JniRuntime.implement_sig([b\"" +
    ir.binary +
    "\"], (__sig, " +
    arg_name +
    ") => {\n",
  )
  for i, br in branches {
    let kw = if i == 0 { "    if " } else { "    } else if " }
    buf.write_string(kw + br.0 + " {\n")
    buf.write_string(br.1)
  }
  buf.write_string("    } else {\n      None\n    }\n  })\n")
  buf.write_string("  " + ir.moon_name + "::from_jobject(__proxy)\n}\n\n")
  buf.to_string()
}

///|
fn sam_bound(gty : GType, env : Map[String, Bound]) -> Bound? {
  match gty {
    GVar(v) =>
      match env.get(v) {
        Some(b) if b.path != "@JniRuntime.JObject" => Some(b)
        _ => None
      }
    _ => None
  }
}

///|
fn emit_sam_method(
  ir : ClassIr,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
) -> String {
  let env = inherited_env(ir.binary, meth.declared, config, pkg)
  let gen_sig = match parse_method_sig(meth.signature) {
    Some(g) if g.tparams.length() == 0 && g.args.length() == desc.args.length() =>
      Some(g)
    _ => None
  }
  let arg_types : Array[String] = []
  let bounded : Array[String] = []
  let extracts = StringBuilder()
  let call_args : Array[String] = []
  for i, arg in desc.args {
    let kind = effective_param_kind(meth, i, pnames)
    let vb = match gen_sig {
      Some(g) => sam_bound(g.args[i], env)
      None => None
    }
    let idx = i.to_string()
    let avar = "__a" + idx
    call_args.push(avar)
    match vb {
      Some(b) => {
        let opt = !(kind is NonNull)
        let aty = if opt { b.ty + "?" } else { b.ty }
        match b.moon_var {
          Some(mv) => bounded.push(mv)
          None => ()
        }
        arg_types.push(aty)
        extracts.write_string(
          "      let " +
          avar +
          " : " +
          aty +
          " = match __args[" +
          idx +
          "] {\n" +
          object_match_as(b.path, kind, "        ") +
          "      }\n",
        )
      }
      None =>
        match arg {
          Void => return ""
          Object(_) | Array(_) => {
            let arg_desc = jtype_desc(arg)
            let aty = field_moon_ty(arg_desc, kind, config, pkg, false)
            arg_types.push(aty)
            extracts.write_string(
              "      let " +
              avar +
              " : " +
              aty +
              " = match __args[" +
              idx +
              "] {\n" +
              object_match(arg_desc, kind, config, pkg, "        ") +
              "      }\n",
            )
          }
          prim => {
            let uname = unbox_name(prim)
            if uname == "" {
              return ""
            }
            let aty = typed_of(prim, Unknown, config, pkg, false)
            arg_types.push(aty)
            extracts.write_string(
              "      let " +
              avar +
              " = @JniRuntime.unbox_" +
              uname +
              "(__args[" +
              idx +
              "])\n",
            )
          }
        }
    }
  }
  let call_expr = meth.moon_name + "(" + call_args.join(", ") + ")"
  let rk = ret_kind(meth, config, pnames)
  let ret_vb = match gen_sig {
    Some(g) => sam_bound(g.ret, env)
    None => None
  }
  let (ret_ty, call_lines) = match desc.ret {
    Void => ("Unit", "      " + call_expr + "\n      None\n")
    _ if ret_vb is Some(b) => {
      let opt = !(rk is NonNull)
      let rty = if opt { b.ty + "?" } else { b.ty }
      match b.moon_var {
        Some(mv) => bounded.push(mv)
        None => ()
      }
      let body = if opt {
        "      match " +
        call_expr +
        " {\n        None => None\n        Some(__v) => Some(__v.as_jobject())\n      }\n"
      } else {
        "      Some(" + call_expr + ".as_jobject())\n"
      }
      (rty, body)
    }
    Object(name) if name == "java/lang/String" => {
      let opt = !(rk is NonNull)
      let rty = if opt { "String?" } else { "String" }
      let body = if opt {
        "      match " +
        call_expr +
        " {\n        None => None\n        Some(__s) => @JniRuntime.jstring(__s)\n      }\n"
      } else {
        "      @JniRuntime.jstring(" + call_expr + ")\n"
      }
      (rty, body)
    }
    Object(_) | Array(_) => {
      let opt = !(rk is NonNull)
      let ret_desc = jtype_desc(desc.ret)
      let rty = field_moon_ty(ret_desc, rk, config, pkg, false)
      let body = if opt {
        "      match " +
        call_expr +
        " {\n        None => None\n        Some(__v) => Some(__v.as_jobject())\n      }\n"
      } else {
        "      Some(" + call_expr + ".as_jobject())\n"
      }
      (rty, body)
    }
    prim => {
      let uname = unbox_name(prim)
      if uname == "" {
        return ""
      }
      let rty = typed_of(prim, Unknown, config, pkg, false)
      (rty, "      Some(@JniRuntime.box_" + uname + "(" + call_expr + "))\n")
    }
  }
  let own_moon = class_vars(ir.binary)
  let (_, full) = gen_parts(ir.binary, ir.moon_name)
  let clause = if own_moon.length() == 0 {
    ""
  } else {
    "[" +
    own_moon
    .map(v => {
      if bounded.contains(v) {
        v + " : @JniRuntime.JavaObject"
      } else {
        v
      }
    })
    .join(", ") +
    "]"
  }
  let fname = if meth.moon_name == "implement" {
    "implement_" + meth.moon_name
  } else if ir.methods.iter().any(m => m.moon_name == "implement") {
    "implement_sam"
  } else {
    "implement"
  }
  let buf = StringBuilder()
  buf.write_string(
    "///|\n/// Proxy implementing `" +
    dotted(ir.binary) +
    "." +
    meth.name +
    "`.\n",
  )
  buf.write_string("pub fn" + clause + " " + ir.moon_name + "::" + fname + "(")
  buf.write_string(meth.moon_name + " : (")
  buf.write_string(arg_types.join(", "))
  buf.write_string(
    ") -> " + ret_ty + " raise?) -> " + full + " raise @JniRuntime.JniError {\n",
  )
  let arg_name = if arg_types.length() == 0 { "_args" } else { "__args" }
  buf.write_string(
    "  let __proxy = @JniRuntime.implement_sig([b\"" +
    ir.binary +
    "\"], (__sig, " +
    arg_name +
    ") => {\n",
  )
  let cond = if arg_types.length() == 0 {
    "    if __sig == \"" + meth.name + meth.descriptor + "\" {\n"
  } else {
    "    if __sig == \"" +
    meth.name +
    meth.descriptor +
    "\" && __args.length() >= " +
    arg_types.length().to_string() +
    " {\n"
  }
  buf.write_string(cond)
  buf.write_string(extracts.to_string())
  buf.write_string(call_lines)
  buf.write_string("    } else {\n      None\n    }\n  })\n")
  buf.write_string("  " + ir.moon_name + "::from_jobject(__proxy)\n}\n\n")
  buf.to_string()
}

///|
fn object_truncated(
  binary : String,
  config : TransConfig,
  pkg : String,
) -> Bool {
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
      match parse_method_sig(meth.signature) {
        Some(gen) => {
          gtype_binaries(gen.ret, bins)
          for a in gen.args {
            gtype_binaries(a, bins)
          }
        }
        None => ()
      }
      i = 0
      while i < bins.length() {
        if object_truncated(bins[i], config, pkg) !=
          object_truncated(bins[i], config, parent_pkg) {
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
  binary : String,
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
          let env = inherited_env(binary, meth.declared, config, pkg)
          let typing = method_typing(
            meth,
            desc.args.length(),
            env,
            class_vars(binary),
            config,
            pkg,
          )
          let (_, full) = gen_parts(binary, ty)
          let anchor = docs_method_anchor(meth.declared, meth.name, desc)
          let desc = view_desc(meth.descriptor, desc, typing)
          let ret = method_ret(full, meth, desc, config, pkg, pnames, typing)
          let raises = meth.checked_throws.length() > 0
          let api_check = api_guard(meth.since, meth.removed, config.min_sdk)
          let raise_txt = if raises || api_check != "" {
            " raise @JniRuntime.JniError"
          } else {
            ""
          }
          let parent_vars = class_gen(meth.declared).tparams
          let call = if parent_vars.length() == 0 {
            "self." + as_name(config.type_name(meth.declared)) + "()"
          } else {
            // `super_` cannot clash with a parameter: Java forbids `super`.
            "super_"
          }
          let buf = StringBuilder()
          write_javadoc(
            buf,
            pnames.doc(meth.declared, meth.name, meth.descriptor),
          )
          write_member_docs(
            buf,
            meth.since,
            meth.removed,
            meth.signature,
            config.min_sdk,
          )
          write_since_api(buf, meth.since, meth.removed, config.min_sdk)
          write_docs_link(buf, meth.declared, anchor)
          buf.write_string(
            "pub fn" +
            type_clause(desc, config, pkg, typing) +
            " " +
            ty +
            "::" +
            call_name +
            "(" +
            render_slots(full, meth, desc, config, pkg, pnames, typing) +
            ") -> " +
            ret +
            raise_txt +
            " {\n",
          )
          if parent_vars.length() > 0 {
            let q = qual_type(meth.declared, config, pkg)
            let parts = parent_vars.map(v => {
              match env.get(v) {
                Some(b) => b.ty
                None => "@JniRuntime.JObject"
              }
            })
            buf.write_string(
              "  let super_ : " +
              q +
              "[" +
              parts.join(", ") +
              "] = " +
              q +
              "::from_jobject(self.0)\n",
            )
          }
          buf.write_string(
            "  " +
            call +
            "." +
            call_name +
            "(" +
            forward_args(desc, meth, pnames, typing, config) +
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
  typing : Typing,
  config : TransConfig,
) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < desc.args.length() {
    if i > 0 {
      buf.write_string(", ")
    }
    let name = slot_name(pnames, meth, i)
    // A witness slot standing for a concrete type argument narrows to the
    // exact class the generic parent expects.
    let view = if i < typing.views.length() { typing.views[i] } else { None }
    match view {
      Some(binary) => {
        let call = as_name(config.type_name(binary))
        if effective_param_kind(meth, i, pnames) is Nullable {
          buf.write_string(name + ".map(x => x." + call + "())")
        } else {
          buf.write_string(name + "." + call + "()")
        }
      }
      None => buf.write_string(name)
    }
    i = i + 1
  }
  buf.to_string()
}

///|
/// Name-only shell: struct, `JavaObject`, upcasts. No methods.
pub fn emit_name_shell(
  index : ClassIndex,
  file : ClassFile,
  config : TransConfig,
) -> String {
  set_gen_index(index)
  let ty = config.type_name(file.this_class)
  let pkg = binary_package(file.this_class)
  let buf = StringBuilder()
  buf.write_string("/// java: " + slashes_to_dots(file.this_class) + "\n")
  buf.write_string("/// shell: name only\n")
  let (clause, full) = gen_parts(file.this_class, ty)
  ignore(clause)
  let has_tap = file.methods
    .iter()
    .any(m => snake(m.name) == "tap" || m.name == "tap") ||
    file.fields.iter().any(f => f.name == "tap")
  buf.write_string("pub struct " + full + "(@JniRuntime.JObject)\n\n")
  buf.write_string(emit_java_object(ty, file.this_class, include_tap=!has_tap))
  buf.write_string(emit_is_trait(ty, file.this_class))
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
      buf.write_string(
        emit_ancestor(ty, file.this_class, ancestors[i], config, pkg, bring),
      )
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
  set_gen_index(index)
  match resolve_class(index, api, binary, config) {
    None => ""
    Some(ir) =>
      emit_ir(
        ir,
        config,
        pnames,
        only_named,
        java_names,
        include_tap=!has_tap_on(ir),
      )
  }
}

///|
fn has_tap_on(ir : ClassIr) -> Bool {
  ir.methods.iter().any(m => m.moon_name == "tap" || m.name == "tap") ||
  ir.fields.iter().any(f => f.name == "tap")
}

///|
fn emit_ir(
  ir : ClassIr,
  config : TransConfig,
  pnames : ParamIndex,
  only_named : Bool,
  java_names : Array[String],
  include_tap~ : Bool = true,
) -> String {
  let buf = StringBuilder()
  let ty = ir.moon_name
  let pkg = binary_package(ir.binary)
  if !only_named {
    write_javadoc(buf, pnames.class_doc(ir.binary))
    write_member_docs(buf, ir.since, ir.removed, ir.signature, config.min_sdk)
    write_since_api(buf, ir.since, ir.removed, config.min_sdk)
    write_docs_link(buf, ir.binary, "")
    buf.write_string("/// java: " + slashes_to_dots(ir.binary) + "\n")
    let (_, full) = gen_parts(ir.binary, ty)
    buf.write_string("pub struct " + full + "(@JniRuntime.JObject)\n\n")
    buf.write_string(emit_java_object(ty, ir.binary, include_tap~))
    buf.write_string(emit_is_trait(ty, ir.binary))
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
      buf.write_string(
        emit_ancestor(ty, ir.binary, ir.ancestors[i], config, pkg, bring),
      )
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
      buf.write_string(
        emit_rich_field(ty, ir.binary, fields[i], config, pkg, moons),
      )
      i = i + 1
    }
  }
  let methods = sort_rich(ir.methods)
  let mut i = 0
  while i < methods.length() {
    if !only_named || list_has(java_names, methods[i].name) {
      buf.write_string(
        emit_rich_method(ty, ir.binary, methods[i], config, pkg, pnames),
      )
    }
    i = i + 1
  }
  if ir.binary == "java/lang/CharSequence" {
    buf.write_string(
      "pub impl ToCharSequence for CharSequence with to_char_sequence(self) {\n  self.0\n}\n\n",
    )
    buf.write_string(
      "pub extend CharSequence with ToCharSequence::{to_char_sequence}\n\n",
    )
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
fn tier_rank(pkg : String, config : TransConfig) -> Int32 {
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
fn qual_type(
  binary : String,
  config : TransConfig,
  current_pkg : String,
) -> String {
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
fn qual_trait(
  binary : String,
  config : TransConfig,
  current_pkg : String,
) -> String {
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
fn emit_is_trait(ty : String, owner : String) -> String {
  let witness = as_name(ty)
  let bound_name = "Is" + ty
  let (clause, full) = gen_parts(owner, ty)
  let body = if clause == "" { "self" } else { ty + "::from_jobject(self.0)" }
  "pub(open) trait " +
  bound_name +
  " {\n  " +
  witness +
  "(Self) -> " +
  ty +
  erased_args(owner) +
  "\n}\n\n" +
  "pub impl" +
  clause +
  " " +
  bound_name +
  " for " +
  full +
  " with " +
  witness +
  "(self) {\n  " +
  body +
  "\n}\n\n" +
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
  owner : String,
  parent : String,
  config : TransConfig,
  pkg : String,
  bring : Bool,
) -> String {
  let simple = config.type_name(parent)
  let witness = as_name(simple)
  let trait_ref = qual_trait(parent, config, pkg)
  let parent_ty = qual_type(parent, config, pkg)
  let (clause, full) = gen_parts(owner, ty)
  if trait_ref == "" {
    if !bring {
      return ""
    }
    "pub fn" +
    clause +
    " " +
    ty +
    "::" +
    witness +
    "(self : " +
    full +
    ") -> @JniRuntime.JObject {\n  self.0\n}\n\n"
  } else {
    let impl_txt = "pub impl" +
      clause +
      " " +
      trait_ref +
      " for " +
      full +
      " with " +
      witness +
      "(self) {\n  " +
      parent_ty +
      "::from_jobject(self.0)\n}\n\n"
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
fn class_trait_name(
  ty : @JniEncode.JType,
  config : TransConfig,
  pkg : String,
) -> String {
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
          write_member_docs(
            buf,
            field.since,
            field.removed,
            field.signature,
            config.min_sdk,
          )
          write_docs_link(buf, owner, field.name)
          buf.write_string(src)
          return buf.to_string()
        }
      }
    None => ()
  }
  let buf = StringBuilder()
  let cell = "f_" + snake(ty) + "__" + snake(field.name)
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
    if field.is_static {
      "get_static_obj"
    } else {
      "get_obj"
    }
  } else if field.is_static {
    access.get_static
  } else {
    access.get
  }
  let set = if is_object_desc(field.descriptor) {
    if field.is_static {
      "set_static_obj"
    } else {
      "set_obj"
    }
  } else if field.is_static {
    access.set_static
  } else {
    access.set
  }
  let (gclause, gfull) = gen_parts(owner, ty)
  let fclause = if field.is_static { "" } else { gclause }
  let self_args = if field.is_static { "()" } else { "(self : " + gfull + ")" }
  let recv = if field.is_static { "()" } else { "(self.0)" }
  let api_check = api_guard(field.since, field.removed, config.min_sdk)
  let getter_raise = if api_check != "" {
    " raise @JniRuntime.JniError"
  } else {
    ""
  }
  write_member_docs(
    buf,
    field.since,
    field.removed,
    field.signature,
    config.min_sdk,
  )
  write_since_api(buf, field.since, field.removed, config.min_sdk)
  write_docs_link(buf, owner, field.name)
  buf.write_string(
    "pub fn" +
    fclause +
    " " +
    ty +
    "::" +
    get_name +
    self_args +
    " -> " +
    ret +
    getter_raise +
    " {\n",
  )
  buf.write_string(api_check)
  if is_object_desc(field.descriptor) {
    buf.write_string("  match " + cell + "." + get + recv + " {\n")
    buf.write_string(
      object_match(field.descriptor, field.null_kind, config, pkg, "    "),
    )
    buf.write_string("  }\n}\n\n")
  } else {
    buf.write_string("  " + cell + "." + get + recv + "\n}\n\n")
  }
  if needs_probe(field.since, field.removed, config.min_sdk) {
    let reflect = "@JniRuntime.field_available(b\"" +
      owner +
      "\", b\"" +
      field.name +
      "\", b\"" +
      field.descriptor +
      "\", " +
      static_flag +
      ")"
    let base = snake(field.name)
    let probe_name = if list_has(moons, base) {
      base + "_field_available"
    } else {
      base + "_available"
    }
    buf.write_string(
      "pub fn " +
      ty +
      "::" +
      probe_name +
      "() -> Bool {\n  " +
      probe_expr(field.since, field.removed, config.min_sdk, reflect) +
      "\n}\n\n",
    )
  }
  if field.is_final {
    // No setter: JNI writes to a final field are undefined (CheckJNI rejects
    // them), and enum constants / singletons are not assignable in Java.
    return buf.to_string()
  }
  let value_ty = field_moon_ty(
    field.descriptor,
    field.null_kind,
    config,
    pkg,
    true,
  )
  let set_self = if field.is_static {
    "(value : " + value_ty + ")"
  } else {
    "(self : " + gfull + ", value : " + value_ty + ")"
  }
  write_since_api(buf, field.since, field.removed, config.min_sdk)
  buf.write_string(
    "pub fn" +
    fclause +
    " " +
    ty +
    "::" +
    set_name +
    set_self +
    " -> Unit" +
    getter_raise +
    " {\n",
  )
  buf.write_string(api_check)
  if is_object_desc(field.descriptor) && is_string_desc(field.descriptor, true) {
    buf.write_string(
      "  let held = " + string_hold("value", field.null_kind is Nullable) + "\n",
    )
    let call_recv = if field.is_static {
      "(Some(held))"
    } else {
      "(self.0, Some(held))"
    }
    buf.write_string(
      "  " +
      cell +
      "." +
      set +
      call_recv +
      "\n  @JniRuntime.keepalive(held)\n}\n\n",
    )
  } else if is_object_desc(field.descriptor) {
    let expr = if field.null_kind is Nullable {
      "match value {\n    None => Some(@JniRuntime.null_object())\n    Some(obj) => Some(obj.as_jobject())\n  }"
    } else {
      "Some(value.as_jobject())"
    }
    let call_recv = if field.is_static {
      "(" + expr + ")"
    } else {
      "(self.0, " + expr + ")"
    }
    buf.write_string("  " + cell + "." + set + call_recv + "\n}\n\n")
  } else {
    let call_recv = if field.is_static { "(value)" } else { "(self.0, value)" }
    buf.write_string("  " + cell + "." + set + call_recv + "\n}\n\n")
  }
  buf.to_string()
}

///|
fn emit_rich_method(
  ty : String,
  binary : String,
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
        Some(invoke) => {
          let typing = method_typing(
            meth,
            desc.args.length(),
            inherited_env(binary, meth.declared, config, pkg),
            class_vars(binary),
            config,
            pkg,
          )
          emit_rich_body(
            ty,
            binary,
            meth,
            view_desc(meth.descriptor, desc, typing),
            invoke,
            config,
            pkg,
            pnames,
            typing,
          )
        }
      }
  }
}

///|
fn invoke_for(
  desc : @JniEncode.MethodDesc,
  is_ctor : Bool,
  is_static : Bool,
) -> String? {
  if is_ctor {
    Some("invoke_new")
  } else {
    invoke_name(desc, false, is_static)
  }
}

///|
fn emit_rich_body(
  ty : String,
  binary : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  invoke : String,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
  typing : Typing,
) -> String {
  let (_, full) = gen_parts(binary, ty)
  let buf = StringBuilder()
  let cell = "m_" + snake(ty) + "__" + meth.moon_name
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
  let ret = method_ret(full, meth, desc, config, pkg, pnames, typing)
  let raises = meth.checked_throws.length() > 0 || ret_needs_raise(meth, desc)
  let api_check = api_guard(meth.since, meth.removed, config.min_sdk)
  let raise_txt = if raises || api_check != "" {
    " raise @JniRuntime.JniError"
  } else {
    ""
  }
  write_javadoc(buf, pnames.doc(meth.declared, meth.name, meth.descriptor))
  write_member_docs(
    buf,
    meth.since,
    meth.removed,
    meth.signature,
    config.min_sdk,
  )
  write_since_api(buf, meth.since, meth.removed, config.min_sdk)
  let real_desc = match @JniEncode.MethodDesc::parse(meth.descriptor) {
    Ok(d) => d
    Err(_) => desc
  }
  write_docs_link(
    buf,
    meth.declared,
    docs_method_anchor(meth.declared, meth.name, real_desc),
  )
  buf.write_string(
    "pub fn" +
    type_clause(desc, config, pkg, typing) +
    " " +
    ty +
    "::" +
    meth.moon_name +
    "(" +
    render_slots(full, meth, desc, config, pkg, pnames, typing) +
    ") -> " +
    ret +
    raise_txt +
    " {\n",
  )
  buf.write_string(api_check)
  let n = desc.args.length()
  let strings = string_slots(desc, typing)
  let ret_desc = meth.descriptor_ret(desc)
  let ret_path = match typing.ret {
    Some(b) => Some(b.path)
    None => None
  }
  let string_ret = ret_path is None &&
    is_string_desc(ret_desc, false) &&
    !is_char_seq(ret_desc)
  let direct : (String, String)? = if n == 0 {
    let fc = fast_invoke_0(desc.ret, meth.is_ctor, meth.is_static, string_ret)
    let frecv = if meth.is_ctor || meth.is_static { "()" } else { "(self.0)" }
    Some((fc, frecv))
  } else if n == 1 && !strings[0] {
    match
      fast_invoke_1(
        desc.ret,
        desc.args[0],
        meth.is_ctor,
        meth.is_static,
        string_ret,
      ) {
      Some(fc) => {
        let a0 = direct_arg_expr(
          buf,
          desc.args[0],
          effective_param_kind(meth, 0, pnames),
          slot_name(pnames, meth, 0),
          config,
          pkg,
          typing.args[0] is Some(_),
          0,
        )
        let frecv = if meth.is_ctor || meth.is_static {
          "(" + a0 + ")"
        } else {
          "(self.0, " + a0 + ")"
        }
        Some((fc, frecv))
      }
      None => None
    }
  } else if n >= 2 && n <= 5 {
    let mut any_str = false
    for s_flag in strings {
      if s_flag {
        any_str = true
        break
      }
    }
    if any_str {
      None
    } else {
      match
        fast_invoke_n(
          desc.ret,
          desc.args,
          meth.is_ctor,
          meth.is_static,
          string_ret,
        ) {
        Some(fc) => {
          let exprs : Array[String] = Array(capacity=n)
          for k in 0..<n {
            exprs.push(
              direct_arg_expr(
                buf,
                desc.args[k],
                effective_param_kind(meth, k, pnames),
                slot_name(pnames, meth, k),
                config,
                pkg,
                typing.args[k] is Some(_),
                k,
              ),
            )
          }
          Some((fc, "(self.0, " + exprs.join(", ") + ")"))
        }
        None => None
      }
    }
  } else {
    None
  }
  match direct {
    Some((fc, frecv)) =>
      write_call(
        buf,
        cell,
        meth,
        desc,
        invoke,
        ty,
        config,
        pkg,
        pnames,
        "",
        raises,
        ret_path,
        strings,
        fast_call=Some(fc),
        fast_recv=frecv,
      )
    None => {
      buf.write_string(
        "  let args = " + cell + ".borrow_args(" + n.to_string() + ")\n",
      )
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
          typing.args[i] is Some(_),
        )
        i = i + 1
      }
      let drop = if strings.contains(true) {
        "  args.drop_locals()\n"
      } else {
        ""
      }
      let release = drop + "  " + cell + ".release_args()\n"
      write_call(
        buf, cell, meth, desc, invoke, ty, config, pkg, pnames, release, raises,
        ret_path, strings,
      )
    }
  }
  buf.write_string("}\n")
  if needs_probe(meth.since, meth.removed, config.min_sdk) {
    let reflect = "@JniRuntime.member_available(b\"" +
      meth.owner +
      "\", b\"" +
      jname +
      "\", b\"" +
      meth.descriptor +
      "\", " +
      static_flag +
      ")"
    buf.write_string(
      "pub fn " +
      ty +
      "::" +
      meth.moon_name +
      "_available() -> Bool {\n  " +
      probe_expr(meth.since, meth.removed, config.min_sdk, reflect) +
      "\n}\n",
    )
  }
  buf.write_string("\n")
  buf.to_string()
}

///|
fn needs_probe(since : Int32, removed : Int32, min_sdk : Int32) -> Bool {
  removed != 0 || since > min_sdk
}

///|
/// The body of a `<member>_available()` companion. A member guarded by
/// `require_api` answers from the same cached API level (true exactly when
/// the call will not raise for the level, about 3 ns); a removed member keeps
/// the reflection probe `reflect` (`GetMethodID` / `GetFieldID`).
fn probe_expr(
  since : Int32,
  removed : Int32,
  min_sdk : Int32,
  reflect : String,
) -> String {
  if removed == 0 && since > min_sdk {
    "@JniRuntime.api_available(" + since.to_string() + ")"
  } else {
    reflect
  }
}

///|
/// A member added after `min_sdk` (and not removed since) starts with
/// `@JniRuntime.require_api(since)`: an older device raises `JniError`
/// instead of aborting on a method or field it does not have.
fn api_guard(since : Int32, removed : Int32, min_sdk : Int32) -> String {
  if removed == 0 && since > min_sdk {
    "  @JniRuntime.require_api(" + since.to_string() + ")\n"
  } else {
    ""
  }
}

///|
fn android_version_name(api : Int32) -> String {
  if api == 34 {
    "14"
  } else if api == 35 {
    "15"
  } else if api == 36 {
    "16"
  } else if api > 33 {
    (api - 20).to_string()
  } else {
    api.to_string()
  }
}

///|
fn write_since_api(
  buf : StringBuilder,
  since : Int32,
  removed : Int32,
  min_sdk : Int32,
) -> Unit {
  if removed == 0 && since > min_sdk {
    buf.write_string(
      "/// Since: Android " +
      android_version_name(since) +
      " (API " +
      since.to_string() +
      ") (floor API " +
      min_sdk.to_string() +
      "); older devices raise JniError (is_unavailable()).\n",
    )
  }
}

///|
fn kind_of_src(n : Int32) -> NullKind {
  if n == 1 {
    NonNull
  } else if n == 2 {
    Nullable
  } else {
    Unknown
  }
}

///|
fn ret_kind(
  meth : RichMethod,
  config : TransConfig,
  pnames : ParamIndex,
) -> NullKind {
  if config.forces_nonnull(meth.declared, meth.name, meth.descriptor) ||
    config.forces_nonnull(meth.owner, meth.name, meth.descriptor) ||
    overrides_nonnull(meth, config) {
    return NonNull
  }
  if !(meth.ret_null is Unknown) {
    return meth.ret_null
  }
  let from_source = match
    pnames.source_null(meth.declared, meth.name, meth.descriptor) {
    Some(kinds) =>
      if kinds.length() > 0 {
        kind_of_src(kinds[0])
      } else {
        Unknown
      }
    None => Unknown
  }
  if from_source is Unknown && is_fluent_builder(meth) {
    NonNull
  } else {
    from_source
  }
}

///|
let ancestors_memo : Map[String, Array[String]] = Map([])

///|
/// A `[nonnull]` pin also holds for overrides with the same descriptor
/// (`Context.getResources` pinned, `ContextWrapper.getResources` reached
/// from `Activity`): an override keeps the Java contract.
fn overrides_nonnull(meth : RichMethod, config : TransConfig) -> Bool {
  if meth.is_static || meth.is_ctor || config.nonnull.length() == 0 {
    return false
  }
  let ancestors = match ancestors_memo.get(meth.declared) {
    Some(hit) => hit
    None => {
      let found = match gen_index.val {
        Some(index) => collect_ancestors(index, meth.declared)
        None => []
      }
      ancestors_memo.set(meth.declared, found)
      found
    }
  }
  ancestors
  .iter()
  .any(a => config.forces_nonnull(a, meth.name, meth.descriptor))
}

///|
/// An unannotated instance method of a `…Builder` / `…Editor` class that
/// returns that same class is a fluent setter (`return this`), so chains
/// do not need an `Option` at every step.
fn is_fluent_builder(meth : RichMethod) -> Bool {
  if meth.is_static || meth.is_ctor {
    return false
  }
  let simple = simple_class_name(meth.declared)
  (simple.has_suffix("Builder") || simple.has_suffix("Editor")) &&
  meth.descriptor.has_suffix(")L" + meth.declared + ";")
}

///|
fn simple_class_name(binary : String) -> String {
  let chars = binary.to_array()
  let mut start = 0
  let mut k = 0
  while k < chars.length() {
    if chars[k] == '/' || chars[k] == '$' {
      start = k + 1
    }
    k = k + 1
  }
  String::from_array(chars[start:])
}

///|
fn effective_param_kind(
  meth : RichMethod,
  index : Int32,
  pnames : ParamIndex,
) -> NullKind {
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
  full : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
  typing : Typing,
) -> String {
  if meth.is_ctor {
    return full
  }
  let kind = ret_kind(meth, config, pnames)
  match typing.ret_ty {
    Some(t) => if kind is NonNull { t } else { t + "?" }
    None => typed_of(desc.ret, kind, config, pkg, false)
  }
}

///|
fn render_slots(
  full : String,
  meth : RichMethod,
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  pnames : ParamIndex,
  typing : Typing,
) -> String {
  let buf = StringBuilder()
  let mut comma = false
  if !(meth.is_ctor || meth.is_static) {
    buf.write_string("self : " + full)
    comma = true
  }
  let mut i = 0
  while i < desc.args.length() {
    if comma {
      buf.write_string(", ")
    }
    let label = slot_name(pnames, meth, i)
    let kind = effective_param_kind(meth, i, pnames)
    let slot = match typing.args[i] {
      Some(t) => if kind is Nullable { t + "?" } else { t }
      None => param_slot(desc, i, kind, config, pkg, typing)
    }
    buf.write_string(label + " : " + slot)
    comma = true
    i = i + 1
  }
  buf.to_string()
}

///|
fn param_kind(meth : RichMethod, index : Int32) -> NullKind {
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
        qual_full(name, config, pkg)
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
  index : Int32,
  arg : String,
  config : TransConfig,
  pkg : String,
  typed : Bool,
) -> Unit {
  match ty {
    Object(name) =>
      if typed {
        let held = "held" + index.to_string()
        if kind is Nullable {
          buf.write_string(
            "  let " +
            held +
            " = match " +
            arg +
            " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj.as_jobject()\n  }\n",
          )
        } else {
          buf.write_string("  let " + held + " = " + arg + ".as_jobject()\n")
        }
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      } else if name == "java/lang/CharSequence" {
        let held = "held" + index.to_string()
        buf.write_string(
          "  let " + held + " = " + arg + ".to_char_sequence()\n",
        )
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      } else if name == "java/lang/String" {
        // A local ref for the call only; write_call emits `args.drop_locals()`.
        let setter = if kind is Nullable {
          "set_string_opt"
        } else {
          "set_string"
        }
        buf.write_string(
          "  args." + setter + "(" + index.to_string() + ", " + arg + ")\n",
        )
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
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      } else if kind is Nullable {
        let held = "held" + index.to_string()
        buf.write_string(
          "  let " +
          held +
          " = match " +
          arg +
          " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj.as_jobject()\n  }\n",
        )
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      } else {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + arg + ".as_jobject()\n")
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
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
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      } else {
        let held = "held" + index.to_string()
        buf.write_string("  let " + held + " = " + arg + ".as_jobject()\n")
        buf.write_string(
          "  args.set_obj(" + index.to_string() + ", " + held + ")\n",
        )
      }
    _ =>
      match setter_name(ty) {
        None => ()
        Some(setter) =>
          buf.write_string(
            "  args." + setter + "(" + index.to_string() + ", " + arg + ")\n",
          )
      }
  }
}

///|
/// Parameters passed as `Args::set_string` locals: `java.lang.String` that is
/// not a type parameter (those go through `as_jobject`).
fn string_slots(desc : @JniEncode.MethodDesc, typing : Typing) -> Array[Bool] {
  let out = []
  for i, arg in desc.args {
    out.push(arg is Object("java/lang/String") && typing.args[i] is None)
  }
  out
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
fn direct_arg_expr(
  buf : StringBuilder,
  ty : @JniEncode.JType,
  kind : NullKind,
  arg : String,
  config : TransConfig,
  pkg : String,
  typed : Bool,
  idx : Int32,
) -> String {
  let held = "held" + idx.to_string()
  match ty {
    Object(name) =>
      if typed {
        if kind is Nullable {
          buf.write_string(
            "  let " +
            held +
            " = match " +
            arg +
            " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj.as_jobject()\n  }\n",
          )
          held
        } else {
          arg + ".as_jobject()"
        }
      } else if name == "java/lang/CharSequence" {
        arg + ".to_char_sequence()"
      } else if class_trait_name(ty, config, pkg) != "" {
        let call = as_name(config.type_name(name))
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
          held
        } else {
          arg + "." + call + "().as_jobject()"
        }
      } else if kind is Nullable {
        buf.write_string(
          "  let " +
          held +
          " = match " +
          arg +
          " {\n    None => @JniRuntime.null_object()\n    Some(obj) => obj.as_jobject()\n  }\n",
        )
        held
      } else {
        arg + ".as_jobject()"
      }
    Array(_) =>
      if kind is Nullable {
        buf.write_string(
          "  let " +
          held +
          " = match " +
          arg +
          " {\n    None => @JniRuntime.null_object()\n    Some(arr) => arr.as_jobject()\n  }\n",
        )
        held
      } else {
        arg + ".as_jobject()"
      }
    _ => arg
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
  ret_path : String?,
  strings : Array[Bool],
  fast_call~ : String? = None,
  fast_recv~ : String = "",
) -> Unit {
  if meth.is_ctor {
    match fast_call {
      Some(fc) =>
        buf.write_string("  let made = " + cell + "." + fc + fast_recv + "\n")
      None => {
        buf.write_string("  let made = " + cell + ".invoke_new(args)\n")
        buf.write_string(release)
        ignore_holds(buf, desc, meth, pnames, strings)
      }
    }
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
      buf.write_string(
        "      " + ty + "::from_jobject(@JniRuntime.null_object())\n    }\n",
      )
      buf.write_string("  }\n")
    }
  } else {
    let recv = match fast_call {
      Some(_) => fast_recv
      None => if meth.is_static { "(args)" } else { "(self.0, args)" }
    }
    let obj_ret = match desc.ret {
      Object(_) | Array(_) => true
      _ => false
    }
    let ret_desc = meth.descriptor_ret(desc)
    let string_ret = ret_path is None &&
      is_string_desc(ret_desc, false) &&
      !is_char_seq(ret_desc)
    if obj_ret && string_ret {
      // Copied out of a local ref: no global ref or JObject for the result.
      let call = match fast_call {
        Some(fc) => fc
        None =>
          if meth.is_static {
            "invoke_static_string"
          } else {
            "invoke_string"
          }
      }
      buf.write_string("  let value = " + cell + "." + call + recv + "\n")
      if fast_call is None {
        buf.write_string(release)
        ignore_holds(buf, desc, meth, pnames, strings)
      }
      if meth.checked_throws.length() > 0 {
        buf.write_string("  @JniRuntime.check_jni()\n")
      }
      if ret_kind(meth, config, pnames) is NonNull {
        buf.write_string(
          "  match value {\n    None => {\n      @JniRuntime.abort_null()\n      \"\"\n    }\n    Some(text) => text\n  }\n",
        )
      } else {
        buf.write_string("  value\n")
      }
    } else if obj_ret {
      let call = match fast_call {
        Some(fc) => fc
        None => invoke
      }
      buf.write_string("  let value = " + cell + "." + call + recv + "\n")
      if fast_call is None {
        buf.write_string(release)
        ignore_holds(buf, desc, meth, pnames, strings)
      }
      if meth.checked_throws.length() > 0 {
        buf.write_string("  @JniRuntime.check_jni()\n")
      }
      buf.write_string("  match value {\n")
      let arms = match ret_path {
        Some(path) =>
          object_match_as(path, ret_kind(meth, config, pnames), "    ")
        None =>
          object_match(
            meth.descriptor_ret(desc),
            ret_kind(meth, config, pnames),
            config,
            pkg,
            "    ",
          )
      }
      buf.write_string(arms)
      buf.write_string("  }\n")
    } else {
      let call = match fast_call {
        Some(fc) => fc
        None => invoke
      }
      let is_void = match desc.ret {
        Void => true
        _ => false
      }
      if is_void {
        buf.write_string("  " + cell + "." + call + recv + "\n")
        if fast_call is None {
          buf.write_string(release)
          ignore_holds(buf, desc, meth, pnames, strings)
        }
        if raises {
          buf.write_string("  @JniRuntime.check_jni()\n")
        }
      } else {
        buf.write_string("  let value = " + cell + "." + call + recv + "\n")
        if fast_call is None {
          buf.write_string(release)
          ignore_holds(buf, desc, meth, pnames, strings)
        }
        if raises {
          buf.write_string("  @JniRuntime.check_jni()\n")
        }
        buf.write_string("  value\n")
      }
    }
  }
}

///|
fn RichMethod::descriptor_ret(
  self : RichMethod,
  desc : @JniEncode.MethodDesc,
) -> String {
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
      indent +
      "None => None\n" +
      indent +
      "Some(obj) => Some(obj.as_string())\n"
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
      indent +
      "None => None\n" +
      indent +
      "Some(obj) => Some(" +
      moon +
      "::from_jobject(obj))\n"
    }
  }
}

///|
/// Match arms converting a `JObject?` with `path::from_jobject` (a type
/// variable or a concrete wrapper path).
fn object_match_as(path : String, kind : NullKind, indent : String) -> String {
  if kind is NonNull {
    indent +
    "None => {\n" +
    indent +
    "  @JniRuntime.abort_null()\n" +
    indent +
    "  " +
    path +
    "::from_jobject(@JniRuntime.null_object())\n" +
    indent +
    "}\n" +
    indent +
    "Some(obj) => " +
    path +
    "::from_jobject(obj)\n"
  } else {
    indent +
    "None => None\n" +
    indent +
    "Some(obj) => Some(" +
    path +
    "::from_jobject(obj))\n"
  }
}

///|
fn object_moon(
  descriptor : String,
  config : TransConfig,
  pkg : String,
) -> String {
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
  descriptor == "Ljava/lang/String;" ||
  (as_param && descriptor == "Ljava/lang/CharSequence;")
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
  strings : Array[Bool],
) -> Unit {
  ignore(meth)
  ignore(pnames)
  let mut i = 0
  while i < desc.args.length() {
    let hold = match desc.args[i] {
      Object(_) | Array(_) => !strings[i]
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
fn write_docs_link(
  buf : StringBuilder,
  binary : String,
  anchor : String,
) -> Unit {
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
fn docs_method_anchor(
  binary : String,
  name : String,
  desc : @JniEncode.MethodDesc,
) -> String {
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
fn write_member_docs(
  buf : StringBuilder,
  since : Int32,
  removed : Int32,
  signature : String,
  min_sdk : Int32,
) -> Unit {
  if removed > 0 && since > min_sdk {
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
fn array_type_of(
  inner : @JniEncode.JType,
  config : TransConfig,
  pkg : String,
) -> String {
  match inner {
    Boolean => "@JniRuntime.JBooleanArray"
    Byte => "@JniRuntime.JByteArray"
    Char => "@JniRuntime.JCharArray"
    Short => "@JniRuntime.JShortArray"
    Int => "@JniRuntime.JIntArray"
    Long => "@JniRuntime.JLongArray"
    Float => "@JniRuntime.JFloatArray"
    Double => "@JniRuntime.JDoubleArray"
    Object(name) =>
      "@JniRuntime.JObjectArray[" + qual_full(name, config, pkg) + "]"
    Array(nested) =>
      "@JniRuntime.JObjectArray[" + array_type_of(nested, config, pkg) + "]"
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
fn slot_is_generic(
  ty : @JniEncode.JType,
  config : TransConfig,
  pkg : String,
) -> Bool {
  is_seq_type(ty) || class_trait_name(ty, config, pkg) != ""
}

///|
fn witness_slot(
  desc : @JniEncode.MethodDesc,
  index : Int32,
  config : TransConfig,
  pkg : String,
  typing : Typing,
) -> Bool {
  let typed = index < typing.args.length() && typing.args[index] is Some(_)
  !typed && slot_is_generic(desc.args[index], config, pkg)
}

///|
fn generic_total(
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  typing : Typing,
) -> Int32 {
  let mut n = 0
  let mut i = 0
  while i < desc.args.length() {
    if witness_slot(desc, i, config, pkg, typing) {
      n = n + 1
    }
    i = i + 1
  }
  n
}

///|
/// Witness variables are `T`/`T0`…; when a Java type variable already uses
/// one of those names they become `W`/`W0`….
fn witness_base(
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  typing : Typing,
) -> String {
  let total = generic_total(desc, config, pkg, typing)
  for base in ["T", "W", "TW"] {
    let mut clash = false
    for i in 0..<desc.args.length() {
      let name = if total <= 1 { base } else { base + i.to_string() }
      if typing.taken.contains(name) {
        clash = true
      }
    }
    if !clash {
      return base
    }
  }
  "TW_"
}

///|
fn generic_var(
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  index : Int32,
  typing : Typing,
) -> String {
  let base = witness_base(desc, config, pkg, typing)
  if generic_total(desc, config, pkg, typing) <= 1 {
    base
  } else {
    base + index.to_string()
  }
}

///|
fn param_slot(
  desc : @JniEncode.MethodDesc,
  index : Int32,
  kind : NullKind,
  config : TransConfig,
  pkg : String,
  typing : Typing,
) -> String {
  let ty = desc.args[index]
  if !witness_slot(desc, index, config, pkg, typing) {
    return typed_of(ty, kind, config, pkg, true)
  }
  let name = generic_var(desc, config, pkg, index, typing)
  if is_seq_type(ty) || !(kind is Nullable) {
    name
  } else {
    name + "?"
  }
}

///|
fn type_clause(
  desc : @JniEncode.MethodDesc,
  config : TransConfig,
  pkg : String,
  typing : Typing,
) -> String {
  let parts : Array[String] = typing.vars.copy()
  let mut i = 0
  while i < desc.args.length() {
    if witness_slot(desc, i, config, pkg, typing) {
      let bound = if is_seq_type(desc.args[i]) {
        seq_bound(pkg)
      } else {
        class_trait_name(desc.args[i], config, pkg)
      }
      parts.push(generic_var(desc, config, pkg, i, typing) + " : " + bound)
    }
    i = i + 1
  }
  if parts.length() == 0 {
    ""
  } else {
    "[" + parts.join(", ") + "]"
  }
}

///|
fn slot_name(pnames : ParamIndex, meth : RichMethod, index : Int32) -> String {
  // The compiler-generated `Enum.valueOf(String name)` has no source.
  if meth.is_static &&
    meth.name == "valueOf" &&
    meth.descriptor == "(Ljava/lang/String;)L" + meth.declared + ";" {
    return "name"
  }
  let pick = fn(names : Array[String]) -> String? {
    if index >= 0 && index < names.length() && names[index] != "" {
      Some(names[index])
    } else {
      None
    }
  }
  // Exact source match, then the class file's own LocalVariableTable (jars
  // and aars keep it; Kotlin classes have no Java source), then the looser
  // source matches.
  let from_lvt = match pick(meth.param_names) {
    Some(n) => Some(safe_ident(n))
    None => None
  }
  let found = match
    pnames.lookup_exact(meth.declared, meth.name, meth.descriptor) {
    Some(names) => pick(names)
    None => None
  }
  let raw = match found {
    Some(n) => n
    None =>
      match from_lvt {
        Some(n) => n
        None =>
          match pnames.lookup(meth.declared, meth.name, meth.descriptor) {
            Some(names) => pick(names).unwrap_or("arg" + index.to_string())
            None => "arg" + index.to_string()
          }
      }
  }
  if is_moon_keyword(raw) {
    raw + "_"
  } else {
    raw
  }
}
