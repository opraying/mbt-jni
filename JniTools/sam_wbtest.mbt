///|
fn sam_meth(
  declared : String,
  name : String,
  descriptor : String,
  access : Int32,
  moon_name : String,
  param_null~ : Array[NullKind] = [],
  ret_null~ : NullKind = Unknown,
  is_static~ : Bool = false,
) -> RichMethod {
  {
    owner: declared,
    declared,
    name,
    descriptor,
    access,
    is_ctor: false,
    is_static,
    checked_throws: [],
    signature: "",
    param_null,
    ret_null,
    since: 1,
    removed: 0,
    moon_name,
    pinned: false,
    param_names: [],
  }
}

///|
fn sam_iface(
  binary : String,
  moon_name : String,
  methods : Array[RichMethod],
) -> ClassIr {
  {
    binary,
    access: 0x0601, // ACC_PUBLIC | ACC_INTERFACE | ACC_ABSTRACT
    super_name: "java/lang/Object",
    interfaces: [],
    signature: "",
    moon_name,
    methods,
    fields: [],
    since: 1,
    removed: 0,
    ancestors: [],
  }
}

///|
test "SAM detection handles default methods, Object redeclarations, and inherited methods" {
  // Two abstract methods -> NOT a SAM (MediaScannerConnectionClient / PrimitiveIterator).
  let non_sam = sam_iface(
    "android/media/MediaScannerConnection$MediaScannerConnectionClient",
    "Client",
    [
      sam_meth(
        "android/media/MediaScannerConnection$MediaScannerConnectionClient", "onScanCompleted",
        "(Ljava/lang/String;Landroid/net/Uri;)V", 0x0401, "on_scan_completed",
      ),
      sam_meth(
        "android/media/MediaScannerConnection$OnScanCompletedListener", "onMediaScannerConnected",
        "()V", 0x0401, "on_media_scanner_connected",
      ),
    ],
  )
  assert_true(sam_abstract_method(non_sam) is None)

  // Default methods + static helpers + redeclared Object equals/hashCode/toString -> STILL a SAM!
  let comparator = sam_iface("java/util/Comparator", "Comparator", [
    sam_meth(
      "java/util/Comparator", "compare", "(Ljava/lang/Object;Ljava/lang/Object;)I",
      0x0401, "compare",
    ),
    sam_meth(
      "java/util/Comparator", "equals", "(Ljava/lang/Object;)Z", 0x0401, "equals",
    ),
    sam_meth(
      "java/util/Comparator", "reversed", "()Ljava/util/Comparator;", 0x0001, // default (non-abstract)
       "reversed",
    ),
    sam_meth(
      "java/util/Comparator",
      "naturalOrder",
      "()Ljava/util/Comparator;",
      0x0009,
      "natural_order",
      is_static=true,
    ),
  ])
  assert_eq(sam_abstract_method(comparator).map(m => m.name), Some("compare"))

  // Inherited abstract method on empty subinterface -> SAM!
  let inherited = sam_iface("demo/SubRunnable", "SubRunnable", [
    sam_meth("java/lang/Runnable", "run", "()V", 0x0401, "run"),
  ])
  assert_eq(sam_abstract_method(inherited).map(m => m.name), Some("run"))

  // Child default method implementing parent's abstract method removes it from SAM count.
  let defaulted_parent = sam_iface("demo/WithDefault", "WithDefault", [
    sam_meth("demo/WithDefault", "a", "()V", 0x0001, "a"),
    sam_meth("demo/Parent", "a", "()V", 0x0401, "a"),
    sam_meth("demo/Parent", "b", "()V", 0x0401, "b"),
  ])
  assert_eq(sam_abstract_method(defaulted_parent).map(m => m.name), Some("b"))

  // Non-interface abstract class is not a SAM.
  let cls : ClassIr = { ..inherited, access: 0x0401, }
  assert_true(sam_abstract_method(cls) is None)
}

///|
test "SAM emission generalizes multi-arg, primitives, Strings, non-void returns, and nullable params" {
  let config = TransConfig::empty()
  // View.OnTouchListener: boolean onTouch(View v, MotionEvent event)
  let on_touch = sam_iface(
    "android/view/View$OnTouchListener",
    "View_OnTouchListener",
    [
      sam_meth(
        "android/view/View$OnTouchListener",
        "onTouch",
        "(Landroid/view/View;Landroid/view/MotionEvent;)Z",
        0x0401,
        "on_touch",
        param_null=[NonNull, Unknown],
      ),
    ],
  )
  let src = emit_sam(on_touch, config, ParamIndex::empty())
  assert_true(
    src.contains(
      "pub fn View_OnTouchListener::implement(on_touch : (View, MotionEvent?) -> Bool raise?) -> View_OnTouchListener raise @JniRuntime.JniError",
    ),
  )
  assert_true(src.contains("@JniRuntime.implement_sig"))
  assert_true(
    src.contains("onTouch(Landroid/view/View;Landroid/view/MotionEvent;)Z"),
  )
  assert_true(src.contains("@JniRuntime.abort_null()"))
  assert_true(src.contains("@JniRuntime.box_bool(on_touch(__a0, __a1))"))

  // Unannotated 1-arg reference param passes T? (does NOT silently drop None!)
  let on_click = sam_iface(
    "android/view/View$OnClickListener",
    "View_OnClickListener",
    [
      sam_meth(
        "android/view/View$OnClickListener",
        "onClick",
        "(Landroid/view/View;)V",
        0x0401,
        "on_click",
        param_null=[Unknown],
      ),
    ],
  )
  let click_src = emit_sam(on_click, config, ParamIndex::empty())
  assert_true(click_src.contains("on_click : (View?) -> Unit raise?"))
  assert_true(click_src.contains("None => None"))
  assert_true(!click_src.contains("None => ()"))

  // Primitives, arrays, String, CharSequence, non-void String return with NonNull vs nullable.
  let complex = sam_iface(
    "android/text/TextWatcherFilter",
    "TextWatcherFilter",
    [
      sam_meth(
        "android/text/TextWatcherFilter",
        "filter",
        "(Ljava/lang/CharSequence;I[Ljava/lang/String;J)Ljava/lang/String;",
        0x0401,
        "filter",
        param_null=[NonNull, Unknown, Unknown, Unknown],
        ret_null=Nullable,
      ),
    ],
  )
  let csrc = emit_sam(complex, config, ParamIndex::empty())
  assert_true(csrc.contains("@JniRuntime.unbox_int(__args[1])"))
  assert_true(csrc.contains("@JniRuntime.unbox_long(__args[3])"))
  assert_true(csrc.contains("@JniRuntime.JObjectArray[@JavaLang.JString]?"))
  assert_true(csrc.contains("@JniRuntime.jstring(__s)"))
}

///|
test "Multi-method interface emission handles optional callbacks, primitive defaults, NonNull required callbacks, and raw JObject skip" {
  let config = TransConfig::empty()
  // Listener interface with 3 abstract methods (void + primitive + NonNull String return)
  let listener = sam_iface(
    "android/net/nsd/NsdManager$DiscoveryListener",
    "NsdManager_DiscoveryListener",
    [
      sam_meth(
        "android/net/nsd/NsdManager$DiscoveryListener", "onDiscoveryStarted", "(Ljava/lang/String;)V",
        0x0401, "on_discovery_started",
      ),
      sam_meth(
        "android/net/nsd/NsdManager$DiscoveryListener", "onServiceFound", "(Landroid/net/nsd/NsdServiceInfo;)V",
        0x0401, "on_service_found",
      ),
      sam_meth(
        "android/net/nsd/NsdManager$DiscoveryListener", "onStartDiscoveryFailed",
        "(Ljava/lang/String;I)V", 0x0401, "on_start_discovery_failed",
      ),
    ],
  )
  assert_eq(interface_abstract_methods(listener).length(), 3)
  let src = emit_sam(listener, config, ParamIndex::empty())
  assert_true(src.contains("pub fn NsdManager_DiscoveryListener::implement("))
  assert_true(src.contains("on_discovery_started? : (String?) -> Unit raise?"))
  assert_true(
    src.contains("on_service_found? : (NsdServiceInfo?) -> Unit raise?"),
  )
  assert_true(
    src.contains("on_start_discovery_failed? : (String?, Int) -> Unit raise?"),
  )
  assert_true(src.contains("@JniRuntime.implement_sig"))
  assert_true(src.contains("onStartDiscoveryFailed(Ljava/lang/String;I)V"))

  // Primitive default returns + NonNull required return
  let mixed = sam_iface("demo/MixedListener", "MixedListener", [
    sam_meth("demo/MixedListener", "onCheck", "(I)Z", 0x0401, "on_check"),
    sam_meth(
      "demo/MixedListener",
      "onTag",
      "()Ljava/lang/String;",
      0x0401,
      "on_tag",
      ret_null=NonNull,
    ),
  ])
  let msrc = emit_sam(mixed, config, ParamIndex::empty())
  assert_true(msrc.contains("on_check? : (Int) -> Bool raise?"))
  assert_true(msrc.contains("on_tag~ : () -> String raise?"))
  assert_true(msrc.contains("None => Some(@JniRuntime.box_bool(false))"))

  // Raw @JniRuntime.JObject back-edge leak skips multi-method ::implement cleanly
  let layered = TransConfig::parse(
    "[layer]\norder = [\"android/view\", \"android/app\"]\n",
  )
  let raw_leak = sam_iface(
    "android/view/BackEdgeListener",
    "BackEdgeListener",
    [
      sam_meth(
        "android/view/BackEdgeListener", "onA", "(Landroid/app/Activity;)V", 0x0401,
        "on_a",
      ),
      sam_meth("android/view/BackEdgeListener", "onB", "()V", 0x0401, "on_b"),
    ],
  )
  assert_eq(emit_sam(raw_leak, layered, ParamIndex::empty()), "")
}
