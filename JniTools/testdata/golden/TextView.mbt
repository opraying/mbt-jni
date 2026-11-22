let m_text_view_append : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"append", b"(Ljava/lang/CharSequence;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#append(java.lang.CharSequence)>
pub fn[T : @JavaLang.ToCharSequence] TextView::append(self : TextView, text : T) -> Unit {
  let args = m_text_view_append.borrow_args(1)
  let held0 = text.to_char_sequence()
  args.set_obj(0, held0)
  m_text_view_append.invoke_void(self.obj, args)
  m_text_view_append.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_append_int_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"append", b"(Ljava/lang/CharSequence;II)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#append(java.lang.CharSequence,%20int,%20int)>
pub fn[T : @JavaLang.ToCharSequence] TextView::append_int_int(self : TextView, text : T, start : Int, end : Int) -> Unit {
  let args = m_text_view_append_int_int.borrow_args(3)
  let held0 = text.to_char_sequence()
  args.set_obj(0, held0)
  args.set_i32(1, start)
  args.set_i32(2, end)
  m_text_view_append_int_int.invoke_void(self.obj, args)
  m_text_view_append_int_int.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_get_auto_size_max_text_size : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"getAutoSizeMaxTextSize", b"()I", false)
/// since: 26
/// Docs: <https://developer.android.com/reference/android/widget/TextView#getAutoSizeMaxTextSize()>
pub fn TextView::get_auto_size_max_text_size(self : TextView) -> Int {
  let args = @JniRuntime.Args::make(0)
  let value = m_text_view_get_auto_size_max_text_size.invoke_i32(self.obj, args)
  value
}

let m_text_view_get_text : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"getText", b"()Ljava/lang/CharSequence;", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#getText()>
pub fn TextView::get_text(self : TextView) -> @JavaLang.CharSequence? {
  let args = @JniRuntime.Args::make(0)
  let value = m_text_view_get_text.invoke_obj(self.obj, args)
  match value {
    None => None
    Some(obj) => Some(@JavaLang.CharSequence::from_jobject(obj))
  }
}

let m_text_view_get_use_bounds_for_width : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"getUseBoundsForWidth", b"()Z", false)
/// since: 35
/// Since API 35 (minSdk 33): raises `JniError` on older devices; `@JniRuntime.api_available(35)` (or the `_available()` companion) checks first.
/// Docs: <https://developer.android.com/reference/android/widget/TextView#getUseBoundsForWidth()>
pub fn TextView::get_use_bounds_for_width(self : TextView) -> Bool raise @JniRuntime.JniError {
  @JniRuntime.require_api(35)
  let args = @JniRuntime.Args::make(0)
  let value = m_text_view_get_use_bounds_for_width.invoke_bool(self.obj, args)
  value
}
pub fn TextView::get_use_bounds_for_width_available() -> Bool {
  @JniRuntime.api_available(35)
}

let m_text_view_measure : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"measure", b"(II)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/view/View#measure(int,%20int)>
pub fn TextView::measure(self : TextView, width_measure_spec : Int, height_measure_spec : Int) -> Unit {
  let args = m_text_view_measure.borrow_args(2)
  args.set_i32(0, width_measure_spec)
  args.set_i32(1, height_measure_spec)
  m_text_view_measure.invoke_void(self.obj, args)
  m_text_view_measure.release_args()
}

let m_text_view_new : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"<init>", b"(Landroid/content/Context;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#TextView(android.content.Context)>
pub fn[T : @AndroidContent.IsContext] TextView::new(context : T) -> TextView {
  let args = m_text_view_new.borrow_args(1)
  let held0 = context.as_context().as_jobject()
  args.set_obj(0, held0)
  let made = m_text_view_new.invoke_new(args)
  m_text_view_new.release_args()
  @JniRuntime.keepalive(held0)
  match made {
    Some(obj) => TextView::from_jobject(obj)
    None => {
      @JniRuntime.abort_null()
      TextView::from_jobject(@JniRuntime.null_object())
    }
  }
}

let m_text_view_new_attribute_set : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"<init>", b"(Landroid/content/Context;Landroid/util/AttributeSet;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#TextView(android.content.Context,%20android.util.AttributeSet)>
pub fn[T0 : @AndroidContent.IsContext, T1 : @AndroidUtil.IsAttributeSet] TextView::new_attribute_set(context : T0, attrs : T1?) -> TextView {
  let args = m_text_view_new_attribute_set.borrow_args(2)
  let held0 = context.as_context().as_jobject()
  args.set_obj(0, held0)
  let held1 = match attrs {
    None => @JniRuntime.null_object()
    Some(obj) => obj.as_attribute_set().as_jobject()
  }
  args.set_obj(1, held1)
  let made = m_text_view_new_attribute_set.invoke_new(args)
  m_text_view_new_attribute_set.release_args()
  @JniRuntime.keepalive(held0)
  @JniRuntime.keepalive(held1)
  match made {
    Some(obj) => TextView::from_jobject(obj)
    None => {
      @JniRuntime.abort_null()
      TextView::from_jobject(@JniRuntime.null_object())
    }
  }
}

let m_text_view_new_attribute_set_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"<init>", b"(Landroid/content/Context;Landroid/util/AttributeSet;I)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#TextView(android.content.Context,%20android.util.AttributeSet,%20int)>
pub fn[T0 : @AndroidContent.IsContext, T1 : @AndroidUtil.IsAttributeSet] TextView::new_attribute_set_int(context : T0, attrs : T1?, def_style_attr : Int) -> TextView {
  let args = m_text_view_new_attribute_set_int.borrow_args(3)
  let held0 = context.as_context().as_jobject()
  args.set_obj(0, held0)
  let held1 = match attrs {
    None => @JniRuntime.null_object()
    Some(obj) => obj.as_attribute_set().as_jobject()
  }
  args.set_obj(1, held1)
  args.set_i32(2, def_style_attr)
  let made = m_text_view_new_attribute_set_int.invoke_new(args)
  m_text_view_new_attribute_set_int.release_args()
  @JniRuntime.keepalive(held0)
  @JniRuntime.keepalive(held1)
  match made {
    Some(obj) => TextView::from_jobject(obj)
    None => {
      @JniRuntime.abort_null()
      TextView::from_jobject(@JniRuntime.null_object())
    }
  }
}

let m_text_view_new_attribute_set_int_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"<init>", b"(Landroid/content/Context;Landroid/util/AttributeSet;II)V", false)
/// since: 21
/// Docs: <https://developer.android.com/reference/android/widget/TextView#TextView(android.content.Context,%20android.util.AttributeSet,%20int,%20int)>
pub fn[T0 : @AndroidContent.IsContext, T1 : @AndroidUtil.IsAttributeSet] TextView::new_attribute_set_int_int(context : T0, attrs : T1?, def_style_attr : Int, def_style_res : Int) -> TextView {
  let args = m_text_view_new_attribute_set_int_int.borrow_args(4)
  let held0 = context.as_context().as_jobject()
  args.set_obj(0, held0)
  let held1 = match attrs {
    None => @JniRuntime.null_object()
    Some(obj) => obj.as_attribute_set().as_jobject()
  }
  args.set_obj(1, held1)
  args.set_i32(2, def_style_attr)
  args.set_i32(3, def_style_res)
  let made = m_text_view_new_attribute_set_int_int.invoke_new(args)
  m_text_view_new_attribute_set_int_int.release_args()
  @JniRuntime.keepalive(held0)
  @JniRuntime.keepalive(held1)
  match made {
    Some(obj) => TextView::from_jobject(obj)
    None => {
      @JniRuntime.abort_null()
      TextView::from_jobject(@JniRuntime.null_object())
    }
  }
}

let m_text_view_set_text : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setText", b"(Ljava/lang/CharSequence;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setText(java.lang.CharSequence)>
pub fn[T : @JavaLang.ToCharSequence] TextView::set_text(self : TextView, text : T) -> Unit {
  let args = m_text_view_set_text.borrow_args(1)
  let held0 = text.to_char_sequence()
  args.set_obj(0, held0)
  m_text_view_set_text.invoke_void(self.obj, args)
  m_text_view_set_text.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_set_text_appearance : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextAppearance", b"(Landroid/content/Context;I)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextAppearance(android.content.Context,%20int)>
pub fn[T : @AndroidContent.IsContext] TextView::set_text_appearance(self : TextView, context : T, res_id : Int) -> Unit {
  let args = m_text_view_set_text_appearance.borrow_args(2)
  let held0 = context.as_context().as_jobject()
  args.set_obj(0, held0)
  args.set_i32(1, res_id)
  m_text_view_set_text_appearance.invoke_void(self.obj, args)
  m_text_view_set_text_appearance.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_set_text_appearance_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextAppearance", b"(I)V", false)
/// since: 23
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextAppearance(int)>
pub fn TextView::set_text_appearance_int(self : TextView, res_id : Int) -> Unit {
  let args = m_text_view_set_text_appearance_int.borrow_args(1)
  args.set_i32(0, res_id)
  m_text_view_set_text_appearance_int.invoke_void(self.obj, args)
  m_text_view_set_text_appearance_int.release_args()
}

let m_text_view_set_text_array_char_int_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setText", b"([CII)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setText(char[],%20int,%20int)>
pub fn TextView::set_text_array_char_int_int(self : TextView, text : @JniRuntime.JCharArray, start : Int, len : Int) -> Unit {
  let args = m_text_view_set_text_array_char_int_int.borrow_args(3)
  let held0 = text.as_jobject()
  args.set_obj(0, held0)
  args.set_i32(1, start)
  args.set_i32(2, len)
  m_text_view_set_text_array_char_int_int.invoke_void(self.obj, args)
  m_text_view_set_text_array_char_int_int.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_set_text_buffer_type : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setText", b"(Ljava/lang/CharSequence;Landroid/widget/TextView$BufferType;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setText(java.lang.CharSequence,%20android.widget.TextView.BufferType)>
pub fn[T0 : @JavaLang.ToCharSequence, T1 : IsTextView_BufferType] TextView::set_text_buffer_type(self : TextView, text : T0, type_ : T1) -> Unit {
  let args = m_text_view_set_text_buffer_type.borrow_args(2)
  let held0 = text.to_char_sequence()
  args.set_obj(0, held0)
  let held1 = type_.as_text_view_buffer_type().as_jobject()
  args.set_obj(1, held1)
  m_text_view_set_text_buffer_type.invoke_void(self.obj, args)
  m_text_view_set_text_buffer_type.release_args()
  @JniRuntime.keepalive(held0)
  @JniRuntime.keepalive(held1)
}

let m_text_view_set_text_color : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextColor", b"(I)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextColor(int)>
pub fn TextView::set_text_color(self : TextView, color : Int) -> Unit {
  let args = m_text_view_set_text_color.borrow_args(1)
  args.set_i32(0, color)
  m_text_view_set_text_color.invoke_void(self.obj, args)
  m_text_view_set_text_color.release_args()
}

let m_text_view_set_text_color_color_state_list : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextColor", b"(Landroid/content/res/ColorStateList;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextColor(android.content.res.ColorStateList)>
pub fn[T : @AndroidContentRes.IsColorStateList] TextView::set_text_color_color_state_list(self : TextView, colors : T) -> Unit {
  let args = m_text_view_set_text_color_color_state_list.borrow_args(1)
  let held0 = colors.as_color_state_list().as_jobject()
  args.set_obj(0, held0)
  m_text_view_set_text_color_color_state_list.invoke_void(self.obj, args)
  m_text_view_set_text_color_color_state_list.release_args()
  @JniRuntime.keepalive(held0)
}

let m_text_view_set_text_int : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setText", b"(I)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setText(int)>
pub fn TextView::set_text_int(self : TextView, resid : Int) -> Unit {
  let args = m_text_view_set_text_int.borrow_args(1)
  args.set_i32(0, resid)
  m_text_view_set_text_int.invoke_void(self.obj, args)
  m_text_view_set_text_int.release_args()
}

let m_text_view_set_text_int_buffer_type : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setText", b"(ILandroid/widget/TextView$BufferType;)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setText(int,%20android.widget.TextView.BufferType)>
pub fn[T : IsTextView_BufferType] TextView::set_text_int_buffer_type(self : TextView, resid : Int, type_ : T) -> Unit {
  let args = m_text_view_set_text_int_buffer_type.borrow_args(2)
  args.set_i32(0, resid)
  let held1 = type_.as_text_view_buffer_type().as_jobject()
  args.set_obj(1, held1)
  m_text_view_set_text_int_buffer_type.invoke_void(self.obj, args)
  m_text_view_set_text_int_buffer_type.release_args()
  @JniRuntime.keepalive(held1)
}

let m_text_view_set_text_size : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextSize", b"(F)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextSize(float)>
pub fn TextView::set_text_size(self : TextView, size : Float) -> Unit {
  let args = m_text_view_set_text_size.borrow_args(1)
  args.set_f32(0, size)
  m_text_view_set_text_size.invoke_void(self.obj, args)
  m_text_view_set_text_size.release_args()
}

let m_text_view_set_text_size_int_float : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"android/widget/TextView", b"setTextSize", b"(IF)V", false)
/// since: 1
/// Docs: <https://developer.android.com/reference/android/widget/TextView#setTextSize(int,%20float)>
pub fn TextView::set_text_size_int_float(self : TextView, unit : Int, size : Float) -> Unit {
  let args = m_text_view_set_text_size_int_float.borrow_args(2)
  args.set_i32(0, unit)
  args.set_f32(1, size)
  m_text_view_set_text_size_int_float.invoke_void(self.obj, args)
  m_text_view_set_text_size_int_float.release_args()
}

