///|
#borrow(path, data)
extern "C" fn jni_write_file(path : String, data : Bytes) -> Unit = "jni_write_file"

///|
fn repo_bytes(rel : String) -> Bytes {
  let from_root = jni_read_file(rel)
  if from_root.length() > 0 {
    return from_root
  }
  let prefixed = jni_read_file("JniTools/" + rel)
  if prefixed.length() > 0 {
    return prefixed
  }
  if starts_with(rel, "JniTools/") {
    jni_read_file(slice_between(rel, 9, rel.length()))
  } else {
    from_root
  }
}

///|
fn parse_repo(rel : String) -> ClassFile? {
  let bytes = repo_bytes(rel)
  if bytes.length() == 0 {
    None
  } else {
    match ClassFile::parse(bytes) {
      Err(_) => None
      Ok(file) => Some(file)
    }
  }
}

///|
fn sdk_file(name : String) -> String {
  jni_getenv(name)
}

///|
fn android_jar() -> String {
  let direct = sdk_file("ANDROID_JAR")
  if direct != "" {
    return direct
  }
  let home = sdk_file("ANDROID_HOME")
  if home != "" {
    home + "/platforms/android-35/android.jar"
  } else {
    "/opt/homebrew/share/android-commandlinetools/platforms/android-35/android.jar"
  }
}

///|
fn api_xml_path() -> String {
  let home = sdk_file("ANDROID_HOME")
  if home != "" {
    home + "/platforms/android-35/data/api-versions.xml"
  } else {
    "/opt/homebrew/share/android-commandlinetools/platforms/android-35/data/api-versions.xml"
  }
}

///|
fn load_config() -> TransConfig {
  let bytes = repo_bytes("JniTools/translation-config.toml")
  let alt = if bytes.length() > 0 {
    bytes
  } else {
    repo_bytes("translation-config.toml")
  }
  TransConfig::parse(ascii_of(alt))
}

///|
fn ascii_of(bytes : Bytes) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let n = bytes[i].to_int()
    if n < 128 {
      match n.to_char() {
        Some(c) => buf.write_char(c)
        None => ()
      }
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn text_bytes(text : String) -> Bytes {
  let chars = text.to_array()
  Bytes::makei(chars.length(), i => chars[i].to_int().to_byte())
}

///|
fn find_method(
  file : ClassFile,
  name : String,
  descriptor : String,
) -> ClassMethod? {
  let mut i = 0
  while i < file.methods.length() {
    if file.methods[i].name == name && file.methods[i].descriptor == descriptor {
      return Some(file.methods[i])
    }
    i = i + 1
  }
  None
}

///|
fn find_rich(ir : ClassIr, name : String, descriptor : String) -> RichMethod? {
  let mut i = 0
  while i < ir.methods.length() {
    if ir.methods[i].name == name && ir.methods[i].descriptor == descriptor {
      return Some(ir.methods[i])
    }
    i = i + 1
  }
  None
}

///|
fn find_field(file : ClassFile, name : String) -> ClassField? {
  let mut i = 0
  while i < file.fields.length() {
    if file.fields[i].name == name {
      return Some(file.fields[i])
    }
    i = i + 1
  }
  None
}

///|
test "jar reads stored, deflated, and classes.jar inside an aar" {
  let raw = ClassBuilder::new("demo/Child", "java/lang/Object").emit()
  match Jar::open_bytes(zip_stored("demo/Child.class", raw)) {
    None => assert_true(false)
    Some(jar) => {
      assert_eq(jar.count(), 1)
      assert_eq(jar.name_at(0), "demo/Child.class")
      match jar.find("demo/Child.class") {
        None => assert_true(false)
        Some(bytes) =>
          match ClassFile::parse(bytes) {
            Err(_) => assert_true(false)
            Ok(file) => assert_eq(file.this_class, "demo/Child")
          }
      }
      jar.close()
    }
  }
  match Jar::open_bytes(zip_deflated("demo/Child.class", raw)) {
    None => assert_true(false)
    Some(jar) => {
      match jar.find("demo/Child.class") {
        None => assert_true(false)
        Some(bytes) => assert_eq(bytes.length(), raw.length())
      }
      jar.close()
    }
  }
  let classes = zip_stored("demo/Child.class", raw)
  let aar = zip_stored("classes.jar", classes)
  match Jar::open_bytes(aar) {
    None => assert_true(false)
    Some(outer) =>
      match outer.nested("classes.jar") {
        None => assert_true(false)
        Some(inner) => {
          match inner.find("demo/Child.class") {
            None => assert_true(false)
            Some(bytes) => assert_true(bytes.length() > 0)
          }
          inner.close()
        }
      }
  }
}

///|
test "nullability, signature text, and inner class names" {
  match parse_repo("JniTools/testdata/fixtures/demo/Ann.class") {
    None => assert_true(false)
    Some(ann) => check_ann(ann)
  }
  match parse_repo("JniTools/testdata/fixtures/demo/Box.class") {
    None => assert_true(false)
    Some(box) => check_box(box)
  }
  match parse_repo("JniTools/testdata/fixtures/demo/Outer.class") {
    None => assert_true(false)
    Some(outer) => check_outer(outer)
  }
}

///|
fn check_ann(ann : ClassFile) -> Unit raise {
  match find_method(ann, "greet", "(Ljava/lang/String;)Ljava/lang/String;") {
    None => assert_true(false)
    Some(meth) => {
      assert_true(meth.ret_null is NonNull)
      assert_eq(meth.param_null.length(), 1)
      assert_true(meth.param_null[0] is Nullable)
    }
  }
  match find_method(ann, "box", "(Ljava/lang/Object;)Ljava/lang/Object;") {
    None => assert_true(false)
    Some(meth) => {
      assert_true(meth.ret_null is NonNull)
      assert_true(meth.param_null[0] is Nullable)
    }
  }
  match find_method(ann, "recent", "(Ljava/lang/Object;)Ljava/lang/String;") {
    None => assert_true(false)
    Some(meth) => {
      assert_true(meth.ret_null is NonNull)
      assert_true(meth.param_null[0] is Nullable)
    }
  }
}

///|
fn check_box(box : ClassFile) -> Unit raise {
  assert_true(box.signature.contains("Ljava/lang/CharSequence;"))
  match find_field(box, "item") {
    None => assert_true(false)
    Some(field) => assert_true(field.signature.contains("TT;"))
  }
  match
    find_method(
      box, "pick", "(Ljava/lang/CharSequence;)Ljava/lang/CharSequence;",
    ) {
    None => assert_true(false)
    Some(meth) => assert_true(meth.signature.contains("TU;"))
  }
}

///|
fn check_outer(outer : ClassFile) -> Unit raise {
  assert_true(outer.inners.length() >= 2)
  assert_eq(moon_simple_name("demo/Outer$Inner"), "Outer_Inner")
  assert_eq(
    moon_simple_name("android/widget/LinearLayout$LayoutParams"),
    "LinearLayout_LayoutParams",
  )
  let mut saw_inner = false
  let mut i = 0
  while i < outer.inners.length() {
    if outer.inners[i].inner == "demo/Outer$Inner" {
      saw_inner = true
      assert_eq(outer.inners[i].simple, "Inner")
    }
    i = i + 1
  }
  assert_true(saw_inner)
}

///|
test "api-versions since and removed, including the class default" {
  let xml = "<api version=\"3\">\n" +
    "<class name=\"demo/Child\" since=\"5\" removed=\"30\">\n" +
    "<method name=\"old()V\"/>\n" +
    "<method name=\"&lt;init>()V\"/>\n" +
    "<method name=\"fresh()V\" since=\"21\"/>\n" +
    "<method name=\"gone()V\" since=\"8\" removed=\"23\"/>\n" +
    "<field name=\"N\" since=\"21\"/>\n" +
    "<field name=\"OLD\"/>\n" +
    "</class>\n</api>\n"
  let db = ApiDb::parse(xml)
  match db.class_fact("demo/Child") {
    None => assert_true(false)
    Some(fact) => {
      assert_eq(fact.since, 5)
      assert_eq(fact.removed, 30)
    }
  }
  match db.method_fact("demo/Child", "old", "()V") {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 5)
  }
  match db.method_fact("demo/Child", "<init>", "()V") {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 5)
  }
  match db.method_fact("demo/Child", "fresh", "()V") {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 21)
  }
  match db.method_fact("demo/Child", "gone", "()V") {
    None => assert_true(false)
    Some(fact) => {
      assert_eq(fact.since, 8)
      assert_eq(fact.removed, 23)
    }
  }
  match db.field_fact("demo/Child", "N") {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 21)
  }
  match db.field_fact("demo/Child", "OLD") {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 5)
  }
}

///|
test "translation config maps packages, skips, and overload names" {
  let text = "min_sdk = 21\n" +
    "[package]\n" +
    "\"android.widget\" = \"AndroidWidget\"\n" +
    "[skip]\n" +
    "class = [\"android/widget/RemoteViews\"]\n" +
    "[rename]\n" +
    "\"android/widget/TextView\" = \"Label\"\n" +
    "[overload]\n" +
    "\"android/widget/TextView setText (I)V\" = \"set_text_res\"\n"
  let config = TransConfig::parse(text)
  assert_eq(config.min_sdk, 21)
  assert_eq(config.package_name("android/widget"), "AndroidWidget")
  assert_eq(config.package_name("android.view"), "AndroidView")
  assert_true(config.skips("android/widget/RemoteViews"))
  assert_eq(config.type_name("android/widget/TextView"), "Label")
  match config.overload_name("android/widget/TextView", "setText", "(I)V") {
    None => assert_true(false)
    Some(name) => assert_eq(name, "set_text_res")
  }
}

///|
fn rich_at(
  owner : String,
  name : String,
  descriptor : String,
  since : Int32,
) -> RichMethod {
  {
    owner,
    declared: owner,
    name,
    descriptor,
    access: 1,
    is_ctor: name == "<init>",
    is_static: false,
    checked_throws: [],
    signature: "",
    param_null: [],
    ret_null: Unknown,
    since,
    removed: 0,
    moon_name: "",
    pinned: false,
    param_names: [],
  }
}

///|
test "overload names are stable and not declaration order" {
  let reversed = [
    rich_at("android/widget/TextView", "setText", "([CII)V", 1),
    rich_at(
      "android/widget/TextView", "setText", "(Ljava/lang/CharSequence;Landroid/widget/TextView$BufferType;)V",
      1,
    ),
    rich_at(
      "android/widget/TextView", "setText", "(ILandroid/widget/TextView$BufferType;)V",
      1,
    ),
    rich_at(
      "android/widget/TextView", "setText", "(Ljava/lang/CharSequence;)V", 1,
    ),
    rich_at("android/widget/TextView", "setText", "(I)V", 1),
  ]
  let named = name_overloads(reversed, TransConfig::empty())
  match rich_named(named, "(Ljava/lang/CharSequence;)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text")
  }
  match rich_named(named, "(I)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text_int")
  }
  match rich_named(named, "([CII)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text_array_char_int_int")
  }
  match
    rich_named(
      named, "(Ljava/lang/CharSequence;Landroid/widget/TextView$BufferType;)V",
    ) {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text_buffer_type")
  }
  let later = [
    rich_at("android/view/View", "measure", "(II)V", 1),
    rich_at("android/view/View", "measure", "()V", 30),
  ]
  let measured = name_overloads(later, TransConfig::empty())
  match rich_named(measured, "(II)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "measure")
  }
  match rich_named(measured, "()V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "measure_noargs")
  }
  let pinned = TransConfig::parse(
    "[overload]\n\"android/widget/TextView setText (I)V\" = \"set_text_res\"\n",
  )
  let overridden = name_overloads(reversed, pinned)
  match rich_named(overridden, "(I)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text_res")
  }
  let views = [
    rich_at("android/view/ViewGroup", "addView", "(Landroid/view/View;)V", 1),
    rich_at(
      "android/view/ViewGroup", "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V",
      1,
    ),
    rich_at(
      "android/view/ViewGroup", "addView", "(Landroid/view/View;ILandroid/view/ViewGroup$LayoutParams;)V",
      1,
    ),
  ]
  let added = name_overloads(views, TransConfig::empty())
  match
    rich_named(
      added, "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V",
    ) {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "add_view_layout_params")
  }
  match
    rich_named(
      added, "(Landroid/view/View;ILandroid/view/ViewGroup$LayoutParams;)V",
    ) {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "add_view_int_layout_params")
  }
  let extras = [
    rich_at(
      "android/content/Intent", "putExtra", "(Ljava/lang/String;Landroid/os/Bundle;)V",
      1,
    ),
    rich_at("android/content/Intent", "putExtra", "(Ljava/lang/String;I)V", 1),
    rich_at(
      "android/content/Intent", "putExtra", "(Ljava/lang/String;Ljava/lang/String;)V",
      1,
    ),
  ]
  let puts = name_overloads(extras, TransConfig::empty())
  match rich_named(puts, "(Ljava/lang/String;Landroid/os/Bundle;)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "put_extra")
  }
  match rich_named(puts, "(Ljava/lang/String;I)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "put_extra_int")
  }
  match rich_named(puts, "(Ljava/lang/String;Ljava/lang/String;)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "put_extra_string")
  }
  match rich_named(overridden, "(Ljava/lang/CharSequence;)V") {
    None => assert_true(false)
    Some(meth) => assert_eq(meth.moon_name, "set_text")
  }
}

///|
fn rich_named(methods : Array[RichMethod], descriptor : String) -> RichMethod? {
  let mut i = 0
  while i < methods.length() {
    if methods[i].descriptor == descriptor {
      return Some(methods[i])
    }
    i = i + 1
  }
  None
}

///|
test "hierarchy fills checked throws and drops overridden methods" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let api = ApiDb::empty()
      let config = TransConfig::empty()
      match resolve_class(index, api, "java/io/FileInputStream", config) {
        None => assert_true(false)
        Some(ir) =>
          match find_rich(ir, "read", "()I") {
            None => assert_true(false)
            Some(meth) => {
              assert_eq(meth.checked_throws.length(), 1)
              assert_eq(meth.checked_throws[0], "java/io/IOException")
            }
          }
      }
      match resolve_class(index, api, "java/lang/Integer", config) {
        None => assert_true(false)
        Some(ir) =>
          match find_rich(ir, "parseInt", "(Ljava/lang/String;)I") {
            None => assert_true(false)
            Some(meth) => assert_eq(meth.checked_throws.length(), 0)
          }
      }
      match resolve_class(index, api, "java/lang/StringBuilder", config) {
        None => assert_true(false)
        Some(ir) => {
          let mut count = 0
          let mut i = 0
          while i < ir.methods.length() {
            if ir.methods[i].name == "length" &&
              ir.methods[i].descriptor == "()I" {
              count = count + 1
            }
            i = i + 1
          }
          assert_eq(count, 1)
        }
      }
    }
  }
}

///|
test "typed emit of TextView, View, Intent, and String" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let xml = jni_read_file(api_xml_path())
      assert_true(xml.length() > 0)
      let api = ApiDb::parse(ascii_of(xml))
      let config = load_config()
      match resolve_class(index, api, "android/widget/TextView", config) {
        None => assert_true(false)
        Some(ir) => {
          assert_eq(ir.moon_name, "TextView")
          assert_eq(ir.super_name, "android/view/View")
          match find_rich(ir, "setText", "(Ljava/lang/CharSequence;)V") {
            None => assert_true(false)
            Some(meth) => assert_eq(meth.moon_name, "set_text")
          }
          match find_rich(ir, "measure", "(II)V") {
            None => assert_true(false)
            Some(meth) => {
              assert_eq(meth.moon_name, "measure")
              assert_eq(meth.owner, "android/widget/TextView")
              assert_eq(meth.declared, "android/view/View")
            }
          }
          match find_rich(ir, "getAutoSizeMaxTextSize", "()I") {
            None => assert_true(false)
            Some(meth) => assert_eq(meth.since, 26)
          }
          println("TextView.setText")
          print_overloads(ir, "setText")
        }
      }
      match resolve_class(index, api, "android/view/View", config) {
        None => assert_true(false)
        Some(ir) =>
          match find_rich(ir, "measure", "(II)V") {
            None => assert_true(false)
            Some(meth) => println("View.measure -> " + meth.moon_name)
          }
      }
      match resolve_class(index, api, "android/content/Intent", config) {
        None => assert_true(false)
        Some(ir) => {
          println("Intent.putExtra")
          print_overloads(ir, "putExtra")
        }
      }
      let text = emit_typed_named(
        index,
        api,
        "android/widget/TextView",
        config,
        [
          "<init>", "setText", "getText", "setTextSize", "setTextAppearance", "setTextColor",
          "append", "measure", "getAutoSizeMaxTextSize", "getUseBoundsForWidth",
        ],
      )
      assert_true(
        text.contains(
          "pub fn[T : @JavaLang.ToCharSequence] TextView::set_text(self : TextView, text : T) -> Unit",
        ),
      )
      assert_true(
        text.contains(
          "pub fn TextView::text(self : TextView) -> @JavaLang.CharSequence?",
        ),
      )
      assert_true(
        text.contains(
          "pub fn TextView::measure(self : TextView, width_measure_spec : Int, height_measure_spec : Int) -> Unit",
        ),
      )
      assert_true(!text.contains("/// since: 26"))
      // API 26 is at min_sdk 26: no probe, no guard.
      assert_true(!text.contains("auto_size_max_text_size_available"))
      // API 35 is above it: doc line, raise, and the require_api guard.
      assert_true(
        text.contains(
          "/// Since: Android 15 (API 35) (floor API 26); older devices raise JniError (is_unavailable()).",
        ),
      )
      assert_true(
        text.contains(
          "pub fn TextView::use_bounds_for_width_available() -> Bool {\n  @JniRuntime.api_available(35)\n}",
        ),
      )
      assert_true(
        text.contains(
          "pub fn TextView::use_bounds_for_width(self : TextView) -> Bool raise @JniRuntime.JniError {\n  @JniRuntime.require_api(35)\n",
        ),
      )
      assert_true(text.contains("as_jobject()"))
      let string_text = emit_typed_named(
        index,
        api,
        "java/lang/String",
        config,
        ["length", "substring", "charAt"],
      )
      assert_true(
        string_text.contains("pub fn JString::length(self : JString) -> Int"),
      )
      let view_text = emit_typed_named(
        index,
        api,
        "android/view/View",
        config,
        ["measure"],
      )
      assert_true(
        view_text.contains(
          "pub fn View::measure(self : View, width_measure_spec : Int, height_measure_spec : Int) -> Unit",
        ),
      )
      assert_true(!view_text.contains("measure_available"))
      let golden_path = "JniTools/testdata/golden/TextView.mbt"
      let have = repo_bytes(golden_path)
      if have.length() == 0 {
        jni_write_file("/tmp/TextView.mbt", text_bytes(text))
        println("wrote /tmp/TextView.mbt")
        assert_true(false)
      } else {
        assert_eq(ascii_of(have), text)
      }
      let skipped = TransConfig::parse(
        "[skip]\nclass = [\"android/widget/TextView\"]\n",
      )
      assert_eq(emit_typed(index, api, "android/widget/TextView", skipped), "")
    }
  }
}

///|
test "list view bridge drops the erased adapter overload" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let api = ApiDb::empty()
      let config = TransConfig::empty()
      let text = emit_declared(
        index,
        api,
        "android/widget/ListView",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        text.contains("pub fn[T : IsListAdapter] ListView::set_adapter("),
      )
      assert_true(!text.contains("set_adapter_list_adapter"))
      let parent = emit_declared(
        index,
        api,
        "android/widget/AdapterView",
        config,
        ParamIndex::empty(),
      )
      // `AdapterView<T extends Adapter>`: the class variable types the slot.
      // (Abstract: no LocalVariableTable, so no name without sources.)
      assert_true(
        parent.contains(
          "AdapterView::set_adapter(self : AdapterView[T], arg0 : T) -> Unit",
        ),
      )
      let spinner = emit_declared(
        index,
        api,
        "android/widget/Spinner",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        spinner.contains("pub fn[T : IsSpinnerAdapter] Spinner::set_adapter("),
      )
    }
  }
}

///|
fn print_overloads(ir : ClassIr, name : String) -> Unit {
  let mut i = 0
  while i < ir.methods.length() {
    if ir.methods[i].name == name {
      println(
        "  " +
        ir.methods[i].moon_name +
        "  " +
        ir.methods[i].descriptor +
        "  since=" +
        ir.methods[i].since.to_string(),
      )
    }
    i = i + 1
  }
}

///|
test "android.jar class parse time" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let started = jni_now_ms()
      let (ok, bad) = index.parse_all()
      let elapsed = jni_now_ms() - started
      println(
        "android.jar classes=" +
        ok.to_string() +
        " failed=" +
        bad.to_string() +
        " ms=" +
        elapsed.to_string(),
      )
      assert_true(ok > 5000)
      assert_eq(bad, 0)
    }
  }
}

///|
test "api-versions: an override with no entry takes its supertype's level" {
  // android.jar 35: ArrayList declares addLast, api-versions.xml lists it only
  // on SequencedCollection, which List implements since 35.
  let xml = "<api version=\"3\">\n" +
    "<class name=\"java/util/ArrayList\" since=\"1\">\n" +
    "<extends name=\"java/util/AbstractList\"/>\n" +
    "<method name=\"trimToSize()V\"/>\n" +
    "</class>\n" +
    "<class name=\"java/util/AbstractList\" since=\"1\">\n" +
    "<implements name=\"java/util/List\"/>\n" +
    "</class>\n" +
    "<class name=\"java/util/List\" since=\"1\">\n" +
    "<implements name=\"java/util/SequencedCollection\" since=\"35\"/>\n" +
    "<method name=\"add(Ljava/lang/Object;)Z\"/>\n" +
    "</class>\n" +
    "<class name=\"java/util/SequencedCollection\" since=\"35\">\n" +
    "<method name=\"addLast(Ljava/lang/Object;)V\"/>\n" +
    "</class>\n</api>\n"
  let db = ApiDb::parse(xml)
  assert_true(
    db.method_fact("java/util/ArrayList", "addLast", "(Ljava/lang/Object;)V")
    is None,
  )
  match
    db.inherited_method_fact(
      "java/util/ArrayList", "addLast", "(Ljava/lang/Object;)V",
    ) {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 35)
  }
  match
    db.inherited_method_fact(
      "java/util/ArrayList", "add", "(Ljava/lang/Object;)Z",
    ) {
    None => assert_true(false)
    Some(fact) => assert_eq(fact.since, 1)
  }
  assert_true(
    db.inherited_method_fact("java/util/ArrayList", "nope", "()V") is None,
  )
}

///|
test "members above min_sdk get a Since API line and a require_api guard" {
  assert_eq(api_guard(35, 0, 33), "  @JniRuntime.require_api(35)\n")
  assert_eq(api_guard(33, 0, 33), "")
  assert_eq(api_guard(35, 36, 33), "")
  let buf = StringBuilder()
  write_since_api(buf, 34, 0, 33)
  assert_eq(
    buf.to_string(),
    "/// Since: Android 14 (API 34) (floor API 33); older devices raise JniError (is_unavailable()).\n",
  )
  assert_eq(probe_expr(35, 0, 33, "reflect"), "@JniRuntime.api_available(35)")
  assert_eq(probe_expr(21, 30, 33, "reflect"), "reflect")
}

///|
test "J4 and J8: zero-arg getters drop get_ safely and acronyms collapse" {
  assert_eq(ident_token("JSONObject"), "json_object")
  assert_eq(ident_token("URL"), "url")
  assert_eq(ident_token("IOException"), "io_exception")
  assert_eq(ident_token("SQLiteDatabase"), "sq_lite_database")
  assert_eq(ident_token("Build$VERSION"), "build_version")

  let methods = [
    rich_at("demo/Box", "getText", "()Ljava/lang/String;", 1),
    rich_at("demo/Box", "getText", "(I)Ljava/lang/String;", 1),
    rich_at("demo/Box", "getType", "()I", 1),
    rich_at("demo/Box", "getCast", "()I", 1),
    rich_at("demo/Box", "getIsReady", "()Z", 1),
    rich_at("demo/Box", "getFoo", "()I", 1),
    rich_at("demo/Box", "foo", "(I)V", 1),
  ]
  let named = name_overloads(methods, TransConfig::empty())
  assert_eq(named[0].moon_name, "text")
  assert_eq(named[1].moon_name, "get_text")
  assert_eq(named[2].moon_name, "get_type")
  assert_eq(named[3].moon_name, "get_cast")
  assert_eq(named[4].moon_name, "get_is_ready")
  assert_eq(named[5].moon_name, "get_foo")
  assert_eq(named[6].moon_name, "foo")
}
