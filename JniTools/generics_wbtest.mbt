///|
test "signature parser reads class and method generics" {
  match
    parse_class_sig(
      "<E:Ljava/lang/Object;>Ljava/util/AbstractList<TE;>;Ljava/util/List<TE;>;Ljava/util/RandomAccess;",
    ) {
    None => assert_true(false)
    Some(gen) => {
      assert_eq(gen.tparams, ["E"])
      assert_eq(gen.supers.length(), 3)
    }
  }
  match
    parse_class_sig(
      "<K:Ljava/lang/Object;V:Ljava/lang/Object;>Ljava/lang/Object;",
    ) {
    None => assert_true(false)
    Some(gen) => assert_eq(gen.tparams, ["K", "V"])
  }
  match parse_method_sig("<T:Ljava/lang/Object;>(Ljava/lang/Class<TT;>;)TT;") {
    None => assert_true(false)
    Some(gen) => {
      assert_eq(gen.tparams, ["T"])
      assert_eq(gen.args.length(), 1)
      assert_true(gen.ret is GVar("T"))
    }
  }
  // Inner class of a generic outer, wildcards, arrays and primitives.
  match
    parse_method_sig(
      "(ILjava/util/Map<+TK;-TV;>.Entry<*Ljava/lang/String;>;[TE;[I)V",
    ) {
    None => assert_true(false)
    Some(gen) => {
      assert_eq(gen.args.length(), 4)
      assert_true(gen.args[0] is GPrim)
      assert_true(gen.args[2] is GArr(GVar("E")))
      assert_true(gen.args[3] is GArr(GPrim))
    }
  }
  assert_true(parse_method_sig("(Ljava/util/List<TE;") is None)
  assert_true(parse_class_sig("") is None)
  assert_eq(moon_tvar("E"), "E")
  assert_eq(moon_tvar("T1"), "T1")
  assert_eq(moon_tvar("Item"), "TItem")
  assert_eq(moon_tvar("RESULT_T"), "TResultT")
  assert_eq(moon_tvar("T_CONS"), "TCons")
  assert_eq(moon_tvar("Params"), "TParams")
}

///|
test "type arguments degrade wildcards and unknowns to JObject" {
  let config = TransConfig::empty()
  let env : Map[String, Bound] = Map([("E", bound_var("E"))])
  let star = GClass("java/lang/Object", [])
  assert_eq(render_arg(GVar("E"), env, config, "java/util"), "E")
  assert_eq(
    render_arg(GVar("Q"), env, config, "java/util"),
    "@JniRuntime.JObject",
  )
  assert_eq(
    render_arg(GArr(GPrim), env, config, "java/util"),
    "@JniRuntime.JObject",
  )
  ignore(star)
  assert_eq(has_token("Map[K, V]", "K"), true)
  assert_eq(has_token("@JavaLang.KeyEvent", "K"), false)
  assert_eq(has_token("TK", "K"), false)
}

///|
test "generic collections emit typed type parameters" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let api = ApiDb::empty()
      let config = load_config()
      let list = emit_declared(
        index,
        api,
        "java/util/ArrayList",
        config,
        ParamIndex::empty(),
      )
      assert_true(list.contains("pub struct ArrayList[E](@JniRuntime.JObject)"))
      assert_true(
        list.contains(
          "pub impl[E] @JniRuntime.JavaObject for ArrayList[E] with as_jobject(self)",
        ),
      )
      assert_true(list.contains("pub fn[E] ArrayList::new() -> ArrayList[E] {"))
      assert_true(
        list.contains("ArrayList::get(self : ArrayList[E], index : Int) -> E?"),
      )
      assert_true(
        list.contains("ArrayList::add(self : ArrayList[E], e : E) -> Bool"),
      )
      assert_true(
        list.contains("ArrayList::iter(self : ArrayList[E]) -> Iter[E?]"),
      )
      // Erased escape hatch.
      assert_true(
        list.contains("as_array_list(Self) -> ArrayList[@JniRuntime.JObject]"),
      )
      // Inherited members keep the substitution E -> E through List<E>.
      let map = emit_declared(
        index,
        api,
        "java/util/HashMap",
        config,
        ParamIndex::empty(),
      )
      assert_true(map.contains("pub struct HashMap[K, V](@JniRuntime.JObject)"))
      assert_true(
        map.contains("HashMap::iter2(self : HashMap[K, V]) -> Iter2[K?, V?]"),
      )
      assert_true(
        map.contains(
          "HashMap::put(self : HashMap[K, V], key : K, value : V) -> V?",
        ),
      )
      let opt = emit_declared(
        index,
        api,
        "java/util/Optional",
        config,
        ParamIndex::empty(),
      )
      assert_true(opt.contains("pub fn[T] Optional::empty() -> Optional[T]"))
      // A return-only method variable has no MoonBit witness: it degrades.
      assert_true(
        opt.contains(
          "Optional::map(self : Optional[T], mapper : W) -> Optional[@JniRuntime.JObject]",
        ),
      )
      let ctx = emit_declared(
        index,
        api,
        "android/content/Context",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        ctx.contains(
          "(self : Context, service_class : @JavaLang.Class[T]) -> T?",
        ),
      )
      // Raw and non-generic classes are unchanged.
      let view = emit_declared(
        index,
        api,
        "android/view/View",
        config,
        ParamIndex::empty(),
      )
      assert_true(view.contains("pub struct View(@JniRuntime.JObject)"))
    }
  }
}

///|
test "fluent builders and inherited non-null pins" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let api = ApiDb::empty()
      let config = load_config()
      let builder = emit_declared(
        index,
        api,
        "android/app/AlertDialog$Builder",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        builder.contains(
          "AlertDialog_Builder::set_cancelable(self : AlertDialog_Builder, cancelable : Bool) -> AlertDialog_Builder {",
        ),
      )
      assert_true(
        builder.contains(
          "AlertDialog_Builder::create(self : AlertDialog_Builder) -> AlertDialog {",
        ),
      )
      // `[nonnull]` on `Context.getResources` reaches `ContextWrapper`'s override.
      let activity = emit_declared(
        index,
        api,
        "android/app/Activity",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        activity.contains(
          "Activity::resources(self : Activity) -> @AndroidContentRes.Resources {",
        ),
      )
      let inflater = emit_declared(
        index,
        api,
        "android/view/LayoutInflater",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        inflater.contains(
          "LayoutInflater::inflate(self : LayoutInflater, resource : Int, root : T?) -> View?",
        ),
      )
    }
  }
}
