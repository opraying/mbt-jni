///|
#borrow(value)
extern "C" fn jni_string_from_utf16(value : String) -> NullableObject = "jni_string_from_utf16"

///|
#borrow(obj)
extern "C" fn jni_string_to_utf16(obj : JObject) -> String = "jni_string_to_utf16"

///|
/// UTF-16 `NewString`. Embedded U+0000 is preserved.
pub fn jstring(value : String) -> JObject? {
  adopt_if_ok(jni_string_from_utf16(value))
}

///|
/// The UTF-16 contents of a `java.lang.String` (`GetStringRegion`).
pub fn JObject::as_string(self : JObject) -> String {
  jni_string_to_utf16(self)
}
