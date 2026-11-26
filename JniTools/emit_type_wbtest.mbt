///|
test "TextView is one struct and two signatures" {
  let src = emit_class([
    {
      owner: "android/widget/TextView",
      name: "<init>",
      descriptor: "(Landroid/content/Context;)V",
      is_ctor: true,
      is_static: false,
      checked_throws: [],
    },
    {
      owner: "android/widget/TextView",
      name: "setText",
      descriptor: "(Ljava/lang/CharSequence;)V",
      is_ctor: false,
      is_static: false,
      checked_throws: [],
    },
  ])
  assert_true(src.split("pub struct").count() == 2)
  assert_true(src.contains("pub struct TextView(@JniRuntime.JObject)"))
  assert_true(
    src.contains("TextView::new(arg0 : @JniRuntime.JObject) -> TextView?"),
  )
  assert_true(
    src.contains(
      "TextView::set_text(self : TextView, arg0 : @JniRuntime.JObject) -> Unit",
    ),
  )
  assert_true(!src.contains("raise"))
  assert_true(!src.contains("JniEnv"))
}

///|
test "FileInputStream read raises JniError" {
  let src = emit_class([
    {
      owner: "java/io/FileInputStream",
      name: "read",
      descriptor: "()I",
      is_ctor: false,
      is_static: false,
      checked_throws: ["java/io/IOException"],
    },
  ])
  assert_true(src.contains("-> Int raise @JniRuntime.JniError"))
  assert_true(src.contains("check_jni"))
  assert_true(src.split("pub struct").count() == 2)
}

///|
test "empty class emits nothing" {
  let src = emit_class([])
  assert_true(src == "")
}
