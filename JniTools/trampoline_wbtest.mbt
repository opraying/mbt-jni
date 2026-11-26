///|
fn desc_of(text : String) -> @JniEncode.MethodDesc {
  match @JniEncode.MethodDesc::parse(text) {
    Ok(desc) => desc
    Err(_) => abort("bad descriptor " + text)
  }
}

///|
test "every JVM return type has an invoke trampoline" {
  assert_eq(invoke_name(desc_of("()Z"), false, false), Some("invoke_bool"))
  assert_eq(
    invoke_name(desc_of("()B"), false, true),
    Some("invoke_static_byte"),
  )
  assert_eq(invoke_name(desc_of("(I)C"), false, false), Some("invoke_char"))
  assert_eq(invoke_name(desc_of("()S"), false, true), Some("invoke_static_i16"))
  assert_eq(invoke_name(desc_of("(Z[B)V"), false, false), Some("invoke_void"))
  assert_eq(
    invoke_name(desc_of("()Ljava/lang/Object;"), false, false),
    Some("invoke_obj"),
  )
  assert_eq(
    invoke_name(desc_of("(J)D"), false, true),
    Some("invoke_static_f64"),
  )
  assert_eq(invoke_name(desc_of("()V"), true, false), Some("new_object"))
  assert_eq(
    fast_invoke_0(desc_of("()V").ret, false, false, false),
    "invoke_void_0",
  )
  assert_eq(
    fast_invoke_0(desc_of("()Ljava/lang/String;").ret, false, false, true),
    "invoke_string_0",
  )
  assert_eq(
    fast_invoke_0(desc_of("()I").ret, false, true, false),
    "invoke_static_i32_0",
  )
  assert_eq(
    fast_invoke_0(desc_of("()V").ret, true, false, false),
    "invoke_new_0",
  )
  assert_eq(
    fast_invoke_1(
      desc_of("(I)V").ret,
      desc_of("(I)V").args[0],
      false,
      false,
      false,
    ),
    Some("invoke_void_i32"),
  )
  assert_eq(
    fast_invoke_1(
      desc_of("(Ljava/lang/Object;)V").ret,
      desc_of("(Ljava/lang/Object;)V").args[0],
      false,
      false,
      false,
    ),
    Some("invoke_void_obj"),
  )
  assert_eq(
    fast_invoke_1(
      desc_of("(I)Ljava/lang/Object;").ret,
      desc_of("(I)Ljava/lang/Object;").args[0],
      false,
      false,
      false,
    ),
    Some("invoke_obj_i32"),
  )
  assert_eq(
    fast_invoke_1(
      desc_of("(Landroid/content/Context;)V").ret,
      desc_of("(Landroid/content/Context;)V").args[0],
      true,
      false,
      false,
    ),
    Some("invoke_new_obj"),
  )
  assert_eq(
    fast_invoke_1(
      desc_of("(B)I").ret,
      desc_of("(B)I").args[0],
      false,
      false,
      false,
    ),
    None,
  )
  let d_layout = desc_of("(IIII)V")
  assert_eq(
    fast_invoke_n(d_layout.ret, d_layout.args, false, false, false),
    Some("invoke_void_i32_i32_i32_i32"),
  )
  let d_draw_rect = desc_of("(FFFFLandroid/graphics/Paint;)V")
  assert_eq(
    fast_invoke_n(d_draw_rect.ret, d_draw_rect.args, false, false, false),
    Some("invoke_void_f32_f32_f32_f32_obj"),
  )
}

///|
test "docs anchors use Java source types" {
  assert_eq(
    docs_method_anchor(
      "android/content/Intent",
      "putExtra",
      desc_of("(Ljava/lang/String;[I)Landroid/content/Intent;"),
    ),
    "putExtra(java.lang.String,%20int[])",
  )
  assert_eq(
    docs_method_anchor(
      "android/widget/LinearLayout$LayoutParams",
      "<init>",
      desc_of("(II)V"),
    ),
    "LayoutParams(int,%20int)",
  )
  let buf = StringBuilder()
  write_docs_link(buf, "android/view/View$OnClickListener", "")
  assert_eq(
    buf.to_string(),
    "/// Docs: <https://developer.android.com/reference/android/view/View.OnClickListener>\n",
  )
}
