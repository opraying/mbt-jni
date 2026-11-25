///|
/// - **Overlay**: builder-values

///|
/// A Java string as `java.lang.Object`, for adapter items and similar slots.
pub fn Object::from_string(text : String) -> Object? {
  match @JniRuntime.jstring(text) {
    None => None
    Some(obj) => Some(Object::from_jobject(obj))
  }
}
