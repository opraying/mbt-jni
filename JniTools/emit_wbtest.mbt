///|
test "setText stays void" {
  let src = emit_method({
    owner: "android/widget/TextView",
    name: "setText",
    descriptor: "(Ljava/lang/CharSequence;)V",
    is_ctor: false,
    is_static: false,
    checked_throws: [],
  }).unwrap()
  assert_true(src.contains("pub fn TextView::set_text(self : TextView, arg0 : @JniRuntime.JObject) -> Unit {"))
  assert_true(src.contains("let m_text_view_set_text : @JniRuntime.MemberCell"))
  assert_true(src.contains("m_text_view_set_text.borrow_args(1)"))
  assert_true(src.contains("m_text_view_set_text.invoke_void(self.obj, args)"))
  assert_true(src.contains("m_text_view_set_text.release_args()"))
  assert_true(!(src.contains("raise")))
  assert_true(!(src.contains("JniEnv")))
}

///|
test "constructor is optional and static keeps the java type" {
  let ctor = emit_method({
    owner: "android/widget/TextView",
    name: "<init>",
    descriptor: "(Landroid/content/Context;)V",
    is_ctor: true,
    is_static: false,
    checked_throws: [],
  }).unwrap()
  assert_true(ctor.contains("pub fn TextView::new(arg0 : @JniRuntime.JObject) -> TextView? {"))
  assert_true(ctor.contains("let made = m_text_view_new.invoke_new(args)"))
  assert_true(ctor.contains("m_text_view_new.release_args()"))
  assert_true(ctor.contains("Some(TextView::{ obj })"))
  let stat = emit_method({
    owner: "java/lang/System",
    name: "nanoTime",
    descriptor: "()J",
    is_ctor: false,
    is_static: true,
    checked_throws: [],
  }).unwrap()
  assert_true(stat.contains("pub fn System::nano_time() -> Int64 {"))
  assert_true(stat.contains("Args::make(0)"))
  assert_true(stat.contains("m_system_nano_time.invoke_static_i64(args)"))
  assert_true(!(stat.contains("borrow_args")))
  assert_true(!(stat.contains("raise")))
}

///|
test "checked IOException is the only raise" {
  let src = emit_method({
    owner: "java/io/FileInputStream",
    name: "read",
    descriptor: "()I",
    is_ctor: false,
    is_static: false,
    checked_throws: ["java/io/IOException"],
  }).unwrap()
  assert_true(src.contains("-> Int raise @JniRuntime.JniError"))
  assert_true(src.contains("@JniRuntime.check_jni()"))
  let ctor = emit_method({
    owner: "java/io/FileInputStream",
    name: "<init>",
    descriptor: "(Ljava/lang/String;)V",
    is_ctor: true,
    is_static: false,
    checked_throws: ["java/io/FileNotFoundException"],
  }).unwrap()
  assert_true(
    ctor.contains(
      "pub fn FileInputStream::new(arg0 : @JniRuntime.JObject) -> FileInputStream raise @JniRuntime.JniError",
    ),
  )
}

///|
test "compiler_class preserves android.R and android.Manifest nested classes" {
  assert_true(!compiler_class("android/R$id"))
  assert_true(!compiler_class("android/R$style"))
  assert_true(!compiler_class("android/Manifest$permission"))
  assert_true(compiler_class("android/view/View$1"))
  assert_true(compiler_class("androidx/foo/Bar$Companion$lambda$0"))
  assert_true(compiler_class("demo/Iface$DefaultImpls"))
}

///|
test "note_hand_imports preserves hand-written @Pkg. refs and ignores strings/comments" {
  let imports : Array[String] = ["JavaLang"]
  let src =
    #|// @IgnoredPkg.Foo
    #|let a = "@QuotedPkg.Bar"
    #|let b = '@CharPkg.Baz'
    #|let c = @AnnotationOnly
    #|let d = @debug.Repr
    #|let e = @JniRuntime.null_object()
    #|let f = @AndroidSecurityKeystore.KeyGenParameterSpec_Builder::new
    #|let g = @JavaxCryptoSpec.GCMParameterSpec::new
    #|let h = @JavaxCrypto.Cipher::get_instance
  note_hand_imports(src, imports, "AndroidSecurityKeystore")
  assert_eq(imports, ["JavaLang", "JavaxCryptoSpec", "JavaxCrypto"])
}
