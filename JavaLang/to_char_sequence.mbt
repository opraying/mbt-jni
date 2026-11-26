///|
/// - **Overlay**: stdlib-traits

///|
/// A Java `CharSequence` parameter. `String` allocates the JNI string;
/// a `CharSequence` wrapper passes its existing reference.
pub trait ToCharSequence {
  fn to_char_sequence(Self) -> @JniRuntime.JObject
}

///|
pub impl ToCharSequence for String with fn to_char_sequence(self) {
  match @JniRuntime.jstring(self) {
    None => @JniRuntime.null_object()
    Some(obj) => obj
  }
}
