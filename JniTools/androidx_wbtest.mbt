///|
test "androidx package aliases invert to package paths" {
  assert_eq(
    pkg_of_alias("AndroidxRecyclerviewWidget"),
    "androidx/recyclerview/widget",
  )
  assert_eq(
    pkg_of_alias("AndroidxViewpager2Widget"),
    "androidx/viewpager2/widget",
  )
  assert_eq(
    pkg_of_alias("ComGoogleAndroidMaterialButton"),
    "com/google/android/material/button",
  )
  assert_eq(
    alias_of_pkg("androidx/viewpager2/widget"),
    "AndroidxViewpager2Widget",
  )
}

///|
test "compiler-generated classes are not API" {
  assert_true(compiler_class("androidx/lifecycle/Transformations$switchMap$2"))
  assert_true(compiler_class("androidx/core/view/ViewCompat$1"))
  assert_true(compiler_class("androidx/work/Data$DefaultImpls"))
  assert_true(compiler_class("androidx/work/WorkInfo$WhenMappings"))
  assert_true(!compiler_class("androidx/lifecycle/ViewModelProvider$Factory"))
  assert_true(
    !compiler_class("androidx/lifecycle/ViewModelProvider$Factory$Companion"),
  )
  assert_true(!compiler_class("androidx/work/WorkManager"))
}

///|
test "LocalVariableTable names map to parameter slots" {
  let locals = [
    (0, "this"),
    (1, "context"),
    (2, "id"),
    (4, "<set-?>"),
    (5, "$this$apply"),
  ]
  assert_eq(
    names_from_locals(
      "(Landroid/content/Context;JLjava/lang/String;I)V", false, locals,
    ),
    ["context", "id", "", "receiver"],
  )
  assert_eq(names_from_locals("(I)V", true, [(0, "count")]), ["count"])
  assert_eq(names_from_locals("(I)V", true, []), [])
}

///|
test "reserved MoonBit type names get a J prefix" {
  let config = TransConfig::empty()
  assert_eq(config.type_name("kotlin/Unit"), "JUnit")
  assert_eq(config.type_name("kotlin/Result"), "JResult")
  assert_eq(config.type_name("androidx/work/Data"), "Data")
}

///|
test "final fields have no setter and enum constants are non-null" {
  match ClassIndex::open(android_jar()) {
    None => assert_true(false)
    Some(index) => {
      let api = ApiDb::empty()
      let config = load_config()
      let text = emit_declared(
        index,
        api,
        "android/graphics/Bitmap$Config",
        config,
        ParamIndex::empty(),
      )
      assert_true(
        text.contains(
          "pub fn Bitmap_Config::get_argb_8888() -> Bitmap_Config {",
        ),
      )
      assert_true(!text.contains("set_argb_8888"))
      let boolean = emit_declared(
        index,
        api,
        "java/lang/Boolean",
        config,
        ParamIndex::empty(),
      )
      assert_true(boolean.contains("Boolean::get_true()"))
      assert_true(!boolean.contains("Boolean::set_true("))
    }
  }
}
