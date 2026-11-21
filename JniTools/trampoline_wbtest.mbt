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
  assert_eq(invoke_name(desc_of("()B"), false, true), Some("invoke_static_byte"))
  assert_eq(invoke_name(desc_of("(I)C"), false, false), Some("invoke_char"))
  assert_eq(invoke_name(desc_of("()S"), false, true), Some("invoke_static_i16"))
  assert_eq(invoke_name(desc_of("(Z[B)V"), false, false), Some("invoke_void"))
  assert_eq(
    invoke_name(desc_of("()Ljava/lang/Object;"), false, false),
    Some("invoke_obj"),
  )
  assert_eq(invoke_name(desc_of("(J)D"), false, true), Some("invoke_static_f64"))
  assert_eq(invoke_name(desc_of("()V"), true, false), Some("new_object"))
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
