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
      },
      {
        name: "onDetach",
        descriptor: "(Landroid/view/View;D)V",
        key: "on_detach",
        call_super: true,
      },
      {
        name: "make",
        descriptor: "(I)[Ljava/lang/String;",
        key: "make",
        call_super: false,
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
  assert_eq(back.name, "mbt/sub/androidx/recyclerview/widget/RecyclerView$Adapter")
  assert_eq(back.super_name, spec.super_name)
  assert_eq(back.ctors, spec.ctors)
  assert_eq(back.methods.length(), 3)
  assert_eq(back.methods[1].key, "on_detach")
  assert_true(back.methods[1].call_super)
  assert_true(!back.methods[0].call_super)
  assert_true(StubSpec::parse("super x\n") is None)
}

///|
test "stub class has a handle, two constructors per super constructor, overrides" {
  let parsed = match ClassFile::parse(stub_class(stub_fixture())) {
    Ok(c) => c
    Err(e) => abort(e)
  }
  assert_eq(parsed.this_class, "mbt/sub/androidx/recyclerview/widget/RecyclerView$Adapter")
  assert_eq(parsed.super_class, "androidx/recyclerview/widget/RecyclerView$Adapter")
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
    "[subclass]\n\"androidx/work/Worker\" = []\n\"androidx/lifecycle/ViewModel\" = [\"onCleared\"]\n",
  )
  assert_eq(config.subclass.get("androidx/work/Worker"), Some([]))
  assert_eq(config.subclass.get("androidx/lifecycle/ViewModel"), Some(["onCleared"]))
}
