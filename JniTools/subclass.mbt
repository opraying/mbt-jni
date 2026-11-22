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
const ACC_PROTECTED_ : Int = 0x0004

///|
const ACC_FINAL_ : Int = 0x0010

///|
const ACC_BRIDGE_ : Int = 0x0040

///|
const ACC_INTERFACE_ : Int = 0x0200

///|
const ACC_ABSTRACT_ : Int = 0x0400

///|
const ACC_SYNTHETIC_ : Int = 0x1000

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
/// Methods the stub overrides: every abstract method without a concrete
/// implementation in the hierarchy, plus the configured names.
fn subclass_methods(ir : ClassIr, names : Array[String]) -> Array[RichMethod] {
  let concrete : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if !meth.is_static && (meth.access & ACC_ABSTRACT_) == 0 {
      concrete.set(meth.name + meth.descriptor, true)
    }
  }
  let seen : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  let out : Array[RichMethod] = []
  for meth in ir.methods {
    if !overridable(meth) {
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
/// Accessible super constructors (`()V` for an interface).
fn subclass_ctors(ir : ClassIr) -> Array[String] {
  if is_interface_ir(ir) {
    return ["()V"]
  }
  let out : Array[String] = []
  for meth in ir.methods {
    if meth.is_ctor &&
      meth.declared == ir.binary &&
      (meth.access & (ACC_PUBLIC | ACC_PROTECTED_)) != 0 &&
      !out.contains(meth.descriptor) {
      out.push(meth.descriptor)
    }
  }
  out
}

///|
/// The stub description for `ir`, or `None` when it is not configured or
/// cannot be subclassed (final, no accessible constructor).
pub fn subclass_spec(ir : ClassIr, config : TransConfig) -> StubSpec? {
  match config.subclass.get(ir.binary) {
    None => None
    Some(names) => {
      if (ir.access & ACC_FINAL_) != 0 {
        return None
      }
      let ctors = subclass_ctors(ir)
      let methods = subclass_methods(ir, names)
      let iface = is_interface_ir(ir)
      let plain_abstract = !iface && (ir.access & ACC_ABSTRACT_) != 0
      if ctors.length() == 0 || (methods.length() == 0 && !plain_abstract) {
        return None
      }
      Some({
        name: stub_name(ir.binary),
        super_name: if iface { "java/lang/Object" } else { ir.binary },
        interfaces: if iface { [ir.binary] } else { [] },
        ctors,
        methods: methods.map(m => {
          let is_void = match @JniEncode.MethodDesc::parse(m.descriptor) {
            Ok(desc) => desc.ret is Void
            Err(_) => false
          }
          {
            name: m.name,
            descriptor: m.descriptor,
            key: m.moon_name,
            call_super: is_void && !iface && (m.access & ACC_ABSTRACT_) == 0,
          }
        }),
      })
    }
  }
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
  let ctor = ir.methods.search_by(m => m.is_ctor &&
    m.declared == ir.binary &&
    m.descriptor == descriptor)
  for i, arg in arg_types(descriptor) {
    let (names, kinds) = match ctor {
      Some(k) => (ir.methods[k].param_names, ir.methods[k].param_null)
      None => ([], [])
    }
    let kind = if i < kinds.length() { kinds[i] } else { Unknown }
    let raw = if i < names.length() { names[i] } else { "" }
    let base = if raw == "" || !is_plain_ident(raw) { "arg" + i.to_string() } else { snake(raw) }
    let name = if is_moon_keyword(base) || base == "target" || base == "args" || base == "handle" {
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
    "  let args = @JniRuntime.Args::make(" + (params.length() + 1).to_string() + ")\n",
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
            "match @JniRuntime.jstring(" + v + ") {\n" + pad + "  Some(obj) => obj\n" + pad +
            "  None => @JniRuntime.null_object()\n" + pad + "}"
          } else {
            v + ".as_jobject()"
          }
        }
        if optional {
          buf.write_string(
            "  let " + h + " = match " + name + " {\n    None => @JniRuntime.null_object()\n    Some(value) => " +
            conv("value", "    ") + "\n  }\n",
          )
        } else {
          buf.write_string("  let " + h + " = " + conv(name, "  ") + "\n")
        }
        buf.write_string("  args.set_obj(" + slot + ", " + h + ")\n")
        held.push(h)
      }
      _ => buf.write_string("  args." + arg_setter(jty) + "(" + slot + ", " + name + ")\n")
    }
  }
  buf.write_string("  let made = " + cell + ".invoke_new(args)\n")
  for h in held {
    buf.write_string("  @JniRuntime.keepalive(" + h + ")\n")
  }
  buf.write_string("  match made {\n    Some(obj) => " + moon + "::from_jobject(obj)\n    None => {\n")
  if release {
    buf.write_string("      @JniRuntime.drop_override(handle)\n")
  }
  buf.write_string(
    "      @JniRuntime.check_jni()\n      raise @JniRuntime.JniError::Missing\n    }\n  }\n}\n\n",
  )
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
  let java_name = dotted(spec.name)
  let has_trait = spec.methods.length() > 0
  let by_key : @hashmap.HashMap[String, RichMethod] = @hashmap.HashMap::HashMap([])
  for meth in ir.methods {
    if overridable(meth) {
      for m in spec.methods {
        if m.name == meth.name && m.descriptor == meth.descriptor && !by_key.contains(m.key) {
          by_key.set(m.key, meth)
        }
      }
    }
  }
  let buf = StringBuilder()
  if has_trait {
    let decls = StringBuilder()
    let defaults = StringBuilder()
    let bodies = StringBuilder()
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
      bodies.write_string("    \"" + m.key + "\" => {\n")
      let call_args : Array[String] = ["host"]
      for i, arg in desc.args {
        let kind = if i < meth.param_null.length() { meth.param_null[i] } else { Unknown }
        let arg_desc = jtype_desc(arg)
        tys.push(field_moon_ty(arg_desc, kind, config, pkg, false))
        blanks.push("_a" + i.to_string())
        let arg_var = "a" + i.to_string()
        let slot = "args[" + (i + 1).to_string() + "]"
        match arg {
          Object(_) | Array(_) => {
            bodies.write_string("      let " + arg_var + " = match " + slot + " {\n")
            bodies.write_string(object_match(arg_desc, kind, config, pkg, "        "))
            bodies.write_string("      }\n")
          }
          _ =>
            bodies.write_string(
              "      let " + arg_var + " = @JniRuntime.unbox_" + unbox_name(arg) + "(" + slot + ")\n",
            )
        }
        call_args.push(arg_var)
      }
      let ret_desc = jtype_desc(desc.ret)
      let ret_ty = field_moon_ty(ret_desc, meth.ret_null, config, pkg, false)
      let defaulted = m.call_super
      decls.write_string(
        "  " + m.key + "(Self, " + tys.join(", ") + ") -> " + ret_ty + " raise" +
        (if defaulted { " = _" } else { "" }) +
        "\n",
      )
      if defaulted {
        defaults.write_string(
          "///|\n/// Java already ran `super." + m.name + "`.\nimpl " + trait_name + " with " + m.key +
          "(" + blanks.join(", ") + ") {\n  ()\n}\n\n",
        )
      }
      let call = "target." + m.key + "(" + call_args.join(", ") + ")"
      let optional = !(meth.ret_null is NonNull)
      match desc.ret {
        Void => bodies.write_string("      " + call + "\n      None\n")
        Object(name) if name == "java/lang/String" =>
          if optional {
            bodies.write_string(
              "      match " + call + " {\n        None => None\n        Some(text) => @JniRuntime.jstring(text)\n      }\n",
            )
          } else {
            bodies.write_string("      @JniRuntime.jstring(" + call + ")\n")
          }
        Object(_) | Array(_) =>
          if optional {
            bodies.write_string(
              "      match " + call + " {\n        None => None\n        Some(value) => Some(value.as_jobject())\n      }\n",
            )
          } else {
            bodies.write_string("      Some(" + call + ".as_jobject())\n")
          }
        prim =>
          bodies.write_string("      Some(@JniRuntime.box_" + unbox_name(prim) + "(" + call + "))\n")
      }
      bodies.write_string("    }\n")
    }
    buf.write_string(
      "/// MoonBit side of `" + java_name + "`, a generated Java " +
      (if is_interface_ir(ir) { "class implementing" } else { "subclass of" }) +
      " this type.\n/// Each method gets the Java object first. A `raise` becomes a\n" +
      "/// `RuntimeException` in Java. Methods marked `= _` run after Java's `super` call\n" +
      "/// and default to nothing. Build one with `" + moon + "::from_impl` or\n/// `" + moon +
      "::register_impl_factory`.\n",
    )
    buf.write_string("pub(open) trait " + trait_name + " {\n" + decls.to_string() + "}\n\n")
    buf.write_string(defaults.to_string())
    buf.write_string(
      "///|\nfn " + dispatch + "(\n  target : &" + trait_name +
      ",\n  obj : @JniRuntime.JObject,\n  key : String,\n  args : Array[@JniRuntime.JObject?],\n) -> @JniRuntime.JObject? raise {\n",
    )
    buf.write_string("  ignore(args)\n")
    buf.write_string("  let host : " + host + " = " + moon + "::from_jobject(obj)\n")
    buf.write_string("  match key {\n")
    buf.write_string(bodies.to_string())
    buf.write_string("    _ => None\n  }\n}\n\n")
  }
  // The constructor with the fewest parameters.
  let mut pick = spec.ctors[0]
  for c in spec.ctors {
    if arg_types(c).length() < arg_types(pick).length() {
      pick = c
    }
  }
  let params = ctor_params(ir, pick, config, pkg)
  let cell = "m_" + snake(moon) + "_impl_new"
  buf.write_string(
    "let " + cell + " : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b\"" +
    spec.name + "\", b\"<init>\", b\"(J" + slice_between(pick, 1, pick.length()) + "\", false)\n",
  )
  let plist = params.map(p => p.0 + " : " + p.1)
  if has_trait {
    buf.write_string(
      "/// A new `" + java_name + "` whose overridden methods call `target`.\n" +
      "/// The Java object owns `target`: it is released after the object is\n" +
      "/// collected. Keep a `JWeak`, not the object itself, inside `target`.\n",
    )
    buf.write_string(
      "pub fn " + moon + "::from_impl(" + (["target : &" + trait_name] + plist).join(", ") +
      ") -> " + host + " raise @JniRuntime.JniError {\n",
    )
    buf.write_string(
      "  let handle = @JniRuntime.pin_override((obj, key, args) => " + dispatch +
      "(target, obj, key, args))\n",
    )
    write_stub_new(buf, moon, cell, params, true)
  } else {
    buf.write_string(
      "/// A new `" + java_name + "`: this abstract class has no abstract methods.\n",
    )
    buf.write_string(
      "pub fn " + moon + "::new_subclass(" + plist.join(", ") + ") -> " + host +
      " raise @JniRuntime.JniError {\n",
    )
    buf.write_string("  let handle = 0L\n")
    write_stub_new(buf, moon, cell, params, false)
  }
  if has_trait {
    buf.write_string(
      "/// Java code that creates `" + java_name + "` itself (WorkManager, FragmentManager,\n" +
      "/// a manifest entry) gets its MoonBit side from `make`. One factory per class:\n" +
      "/// raises `JniError` (`IllegalStateException`) when one is registered already;\n" +
      "/// use `" + moon + "::replace_impl_factory` to swap it.\n",
    )
    write_factory_fn(buf, moon, host, trait_name, dispatch, spec.name, "register")
    buf.write_string(
      "/// Installs `make` as the factory of `" + java_name + "`, replacing an earlier one\n" +
      "/// (or registering the first). A Java constructor already running the old\n" +
      "/// factory finishes with it; the old factory is released after.\n",
    )
    write_factory_fn(buf, moon, host, trait_name, dispatch, spec.name, "replace")
  }
  buf.write_string("/// `" + java_name + "`, for `Class` arguments and manifests.\n")
  buf.write_string("pub fn " + moon + "::impl_class_name() -> String {\n  \"" + java_name + "\"\n}\n\n")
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
  stub : String,
  verb : String,
) -> Unit {
  buf.write_string(
    "pub fn " + moon + "::" + verb + "_impl_factory(make : (" + host + ") -> &" + trait_name +
    " raise) -> Unit raise @JniRuntime.JniError {\n",
  )
  buf.write_string("  @JniRuntime." + verb + "_override_factory(\"" + stub + "\", obj => {\n")
  buf.write_string("    let target = make(" + moon + "::from_jobject(obj))\n")
  buf.write_string(
    "    @JniRuntime.pin_override((stub, key, args) => " + dispatch + "(target, stub, key, args))\n",
  )
  buf.write_string("  })\n}\n\n")
}
