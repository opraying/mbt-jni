///|
fn stub_fixture() -> StubSpec {
  {
    name: stub_name("androidx/recyclerview/widget/RecyclerView$Adapter"),
    super_name: "androidx/recyclerview/widget/RecyclerView$Adapter",
    interfaces: [],
    ctors: ["()V", "(Landroid/content/Context;J)V"],
    methods: [
      {
        name: "getItemCount",
        descriptor: "()I",
        key: "get_item_count",
        call_super: false,
        annotations: [],
      },
      {
        name: "onDetach",
        descriptor: "(Landroid/view/View;D)V",
        key: "on_detach",
        call_super: true,
        annotations: [],
      },
      {
        name: "make",
        descriptor: "(I)[Ljava/lang/String;",
        key: "make",
        call_super: false,
        annotations: ["Landroid/webkit/JavascriptInterface;"],
      },
    ],
  }
}

///|
test "stub spec text round-trips" {
  let spec = stub_fixture()
  let back = match StubSpec::parse(spec.to_text()) {
    Some(s) => s
    None => abort("parse")
  }
  assert_eq(
    back.name,
    "mbt/sub/androidx/recyclerview/widget/RecyclerView$Adapter",
  )
  assert_eq(back.super_name, spec.super_name)
  assert_eq(back.ctors, spec.ctors)
  assert_eq(back.methods.length(), 3)
  assert_eq(back.methods[1].key, "on_detach")
  assert_true(back.methods[1].call_super)
  assert_true(!back.methods[0].call_super)
  assert_eq(back.methods[2].annotations, [
    "Landroid/webkit/JavascriptInterface;",
  ])
  // Backward compatibility with legacy 5-token lines:
  let legacy = StubSpec::parse(
    "class a\nsuper b\nctor ()V\nmethod m ()V m own\n",
  ).unwrap()
  assert_eq(legacy.methods[0].annotations, [])
  assert_true(StubSpec::parse("super x\n") is None)
}

///|
test "stub class has a handle, two constructors per super constructor, overrides" {
  let bytes = stub_class(stub_fixture())
  assert_true(bytes.find(b"RuntimeVisibleAnnotations") is Some(_))
  assert_true(bytes.find(b"Landroid/webkit/JavascriptInterface;") is Some(_))
  let parsed = match ClassFile::parse(bytes) {
    Ok(c) => c
    Err(e) => abort(e)
  }
  assert_eq(
    parsed.this_class,
    "mbt/sub/androidx/recyclerview/widget/RecyclerView$Adapter",
  )
  assert_eq(
    parsed.super_class,
    "androidx/recyclerview/widget/RecyclerView$Adapter",
  )
  assert_eq(parsed.fields.map(f => f.name), ["handle"])
  let sigs = parsed.methods.map(m => m.name + m.descriptor)
  assert_eq(sigs, [
    "<init>(J)V", "<init>()V", "<init>(JLandroid/content/Context;J)V", "<init>(Landroid/content/Context;J)V",
    "getItemCount()I", "onDetach(Landroid/view/View;D)V", "make(I)[Ljava/lang/String;",
  ])
}

///|
test "interface stub extends Object" {
  let spec : StubSpec = {
    name: stub_name("android/text/TextWatcher"),
    super_name: "java/lang/Object",
    interfaces: ["android/text/TextWatcher"],
    ctors: ["()V"],
    methods: [
      {
        name: "afterTextChanged",
        descriptor: "(Landroid/text/Editable;)V",
        key: "after_text_changed",
        call_super: false,
        annotations: [],
      },
    ],
  }
  let parsed = match ClassFile::parse(stub_class(spec)) {
    Ok(c) => c
    Err(e) => abort(e)
  }
  assert_eq(parsed.super_class, "java/lang/Object")
  assert_eq(parsed.interfaces, ["android/text/TextWatcher"])
  assert_eq(dotted(parsed.this_class), "mbt.sub.android.text.TextWatcher")
}

///|
test "subclass config table parses" {
  let config = TransConfig::parse(
    "[subclass]\n\"androidx/work/Worker\" = []\n\"androidx/lifecycle/ViewModel\" = [\"onCleared\"]\n" +
    "[subclass_manual]\n\"android/view/View\" = [\"onDraw\"]\n" +
    "[subclass_interfaces]\n\"java/lang/Object\" = [\"java.lang.Runnable\"]\n" +
    "[subclass_methods]\n\"java/lang/Object\" = [\"@android.webkit.JavascriptInterface public void postMessage(String)\"]\n",
  )
  assert_eq(config.subclass.get("androidx/work/Worker"), Some([]))
  assert_eq(
    config.subclass.get("androidx/lifecycle/ViewModel"),
    Some(["onCleared"]),
  )
  assert_eq(config.subclass_manual.get("android/view/View"), Some(["onDraw"]))
  assert_eq(
    config.subclass_interfaces.get("java/lang/Object"),
    Some(["java.lang.Runnable"]),
  )
  assert_eq(
    config.subclass_methods.get("java/lang/Object"),
    Some(["@android.webkit.JavascriptInterface public void postMessage(String)"]),
  )
}

///|
test "emit_subclass generates super bridges, manual super, multi-ctor, interfaces, synthetic methods" {
  let cfg = TransConfig::parse(
    "[subclass]\n\"demo/Widget\" = [\"onDraw\", \"onTouch\", \"onPing\"]\n" +
    "[subclass_manual]\n\"demo/Widget\" = [\"onDraw\"]\n" +
    "[subclass_interfaces]\n\"demo/Widget\" = [\"java.lang.Runnable\"]\n" +
    "[subclass_methods]\n\"demo/Widget\" = [\"@android.webkit.JavascriptInterface public void postMessage(String)\"]\n",
  )
  let ir : ClassIr = {
    binary: "demo/Widget",
    access: 0x0021,
    super_name: "java/lang/Object",
    interfaces: [],
    signature: "",
    moon_name: "Widget",
    methods: [
      {
        owner: "demo/Widget",
        declared: "demo/Widget",
        name: "<init>",
        descriptor: "(Landroid/content/Context;)V",
        access: 0x0001,
        is_ctor: true,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [NonNull],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: "new",
        pinned: false,
        param_names: ["context"],
      },
      {
        owner: "demo/Widget",
        declared: "demo/Widget",
        name: "<init>",
        descriptor: "(Landroid/content/Context;I)V",
        access: 0x0001,
        is_ctor: true,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [NonNull, Unknown],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: "new_int",
        pinned: false,
        param_names: ["context", "flags"],
      },
      {
        owner: "demo/Widget",
        declared: "demo/Widget",
        name: "onDraw",
        descriptor: "(Landroid/graphics/Canvas;)V",
        access: 0x0001,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [Unknown],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: "on_draw",
        pinned: false,
        param_names: [],
      },
      {
        owner: "demo/Widget",
        declared: "demo/Widget",
        name: "onTouch",
        descriptor: "(I)Z",
        access: 0x0001,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: "on_touch",
        pinned: false,
        param_names: [],
      },
      {
        owner: "demo/Widget",
        declared: "demo/Widget",
        name: "onPing",
        descriptor: "()V",
        access: 0x0001,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 1,
        removed: 0,
        moon_name: "on_ping",
        pinned: false,
        param_names: [],
      },
    ],
    fields: [],
    since: 1,
    removed: 0,
    ancestors: [],
  }
  let spec = subclass_spec(ir, cfg).unwrap()
  assert_eq(spec.interfaces, ["java/lang/Runnable"])
  assert_eq(spec.ctors, [
    "(Landroid/content/Context;)V", "(Landroid/content/Context;I)V",
  ])
  // onDraw is manual-super (own), onTouch is non-void (own), onPing is void (super), postMessage synthetic (own)
  assert_eq(spec.methods.map(m => m.call_super), [false, false, true, false])
  assert_eq(spec.methods[3].annotations, [
    "Landroid/webkit/JavascriptInterface;",
  ])
  let src = emit_subclass(ir, cfg)
  assert_true(src.contains("pub fn Widget::super_on_draw("))
  assert_true(src.contains("pub fn Widget::super_on_touch("))
  assert_true(src.contains("pub fn Widget::super_on_ping("))
  assert_true(!src.contains("Widget::super_post_message"))
  assert_true(
    src.contains(
      "impl WidgetImpl with on_draw(_self, host, a0) {\n  Widget::super_on_draw(host, a0)\n}",
    ),
  )
  assert_true(
    src.contains(
      "impl WidgetImpl with on_touch(_self, host, a0) {\n  Widget::super_on_touch(host, a0)\n}",
    ),
  )
  assert_true(
    src.contains("impl WidgetImpl with on_ping(_self, _host) {\n  ()\n}"),
  )
  assert_true(
    src.contains("post_message(Self, Widget, String?) -> Unit raise\n"),
  )
  assert_true(src.contains("pub fn Widget::from_impl("))
  assert_true(src.contains("pub fn Widget::from_impl_context_int("))
  assert_true(
    src.contains("pub fn dispatch_widget_impl_fast(") ||
    src.contains("fn dispatch_widget_impl_fast("),
  )
  assert_true(src.contains("@JniRuntime.pin_override_fast("))
}

///|
test "stub_class emits unboxed MbtHandler fast calls without Object[] or primitive boxing for hot signatures" {
  let spec : StubSpec = {
    name: stub_name("demo/HotView"),
    super_name: "java/lang/Object",
    interfaces: [],
    ctors: ["()V"],
    methods: [
      {
        name: "onPulse",
        descriptor: "()V",
        key: "on_pulse",
        call_super: false,
        annotations: [],
      },
      {
        name: "onStep",
        descriptor: "(I)V",
        key: "on_step",
        call_super: false,
        annotations: [],
      },
      {
        name: "onResize",
        descriptor: "(II)V",
        key: "on_resize",
        call_super: false,
        annotations: [],
      },
      {
        name: "onRect",
        descriptor: "(IIII)V",
        key: "on_rect",
        call_super: false,
        annotations: [],
      },
      {
        name: "onLayout",
        descriptor: "(ZIIII)V",
        key: "on_layout",
        call_super: false,
        annotations: [],
      },
      {
        name: "onClick",
        descriptor: "(Landroid/view/View;)V",
        key: "on_click",
        call_super: false,
        annotations: [],
      },
      {
        name: "onTouch",
        descriptor: "(Landroid/view/MotionEvent;)Z",
        key: "on_touch",
        call_super: false,
        annotations: [],
      },
    ],
  }
  let bytes = stub_class(spec)
  assert_true(bytes.find(b"callV") is Some(_))
  assert_true(bytes.find(b"callIV") is Some(_))
  assert_true(bytes.find(b"callIIV") is Some(_))
  assert_true(bytes.find(b"callIIIIV") is Some(_))
  assert_true(bytes.find(b"callZIIIIV") is Some(_))
  assert_true(bytes.find(b"callLV") is Some(_))
  assert_true(bytes.find(b"callLZ") is Some(_))
  assert_true(bytes.find(b"java/lang/Integer") is None)
  assert_true(bytes.find(b"java/lang/Boolean") is None)
  let parsed = ClassFile::parse(bytes)
  assert_true(parsed is Ok(_))
}

///|
test "subclass on class with since > min_sdk uses ir.since floor and guards from_impl" {
  let cfg : TransConfig = {
    ..TransConfig::parse(
      "[subclass]\n\"android/view/WindowInsetsAnimation$Callback\" = [\"onEnd\", \"onFuture\"]\n",
    ),
    min_sdk: 26,
  }
  let ir : ClassIr = {
    binary: "android/view/WindowInsetsAnimation$Callback",
    access: 0x0401,
    super_name: "java/lang/Object",
    interfaces: [],
    signature: "",
    moon_name: "WindowInsetsAnimation_Callback",
    methods: [
      {
        owner: "android/view/WindowInsetsAnimation$Callback",
        declared: "android/view/WindowInsetsAnimation$Callback",
        name: "<init>",
        descriptor: "(I)V",
        access: 0x0001,
        is_ctor: true,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 30,
        removed: 0,
        moon_name: "new",
        pinned: false,
        param_names: ["dispatchMode"],
      },
      {
        owner: "android/view/WindowInsetsAnimation$Callback",
        declared: "android/view/WindowInsetsAnimation$Callback",
        name: "onEnd",
        descriptor: "()V",
        access: 0x0001,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 30,
        removed: 0,
        moon_name: "on_end",
        pinned: false,
        param_names: [],
      },
      {
        owner: "android/view/WindowInsetsAnimation$Callback",
        declared: "android/view/WindowInsetsAnimation$Callback",
        name: "onFuture",
        descriptor: "()V",
        access: 0x0001,
        is_ctor: false,
        is_static: false,
        checked_throws: [],
        signature: "",
        param_null: [],
        ret_null: Unknown,
        since: 34,
        removed: 0,
        moon_name: "on_future",
        pinned: false,
        param_names: [],
      },
    ],
    fields: [],
    since: 30,
    removed: 0,
    ancestors: [],
  }
  let spec = subclass_spec(ir, cfg).unwrap()
  assert_eq(spec.ctors, ["(I)V"])
  assert_eq(spec.methods.map(m => m.name), ["onEnd"])
  let src = emit_subclass(ir, cfg)
  assert_true(src.contains("@JniRuntime.require_api(30)"))
  assert_true(
    src.contains(
      "pub fn WindowInsetsAnimation_Callback::from_impl_available() -> Bool",
    ),
  )
  assert_true(!src.contains("on_future"))
}
