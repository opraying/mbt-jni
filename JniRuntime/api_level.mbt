///|
/// The device's API level (`Build.VERSION.SDK_INT`), read once from
/// `android_get_device_api_level()` and cached in C. On the host it is a
/// large number, so `require_api` never raises there.
pub fn device_api() -> Int {
  jni_device_api()
}

///|
extern "C" fn jni_device_api() -> Int = "jni_device_api"

///|
/// True when the device is at API `level` or newer: exactly when
/// `require_api(level)` does not raise. Generated `<member>_available()`
/// companions of members above minSdk call this (one cached int compare).
pub fn api_available(level : Int) -> Bool {
  jni_device_api() >= level
}

///|
/// The guard generated bindings put in front of a member newer than
/// `min_sdk` (`JniTools/translation-config.toml`): one C call that loads a
/// cached int and compares. Below `level` it raises
/// `JniError::Exception(UnsupportedOperationException)` with the message
/// `requires API <level>, device is <n>` instead of letting JNI abort on a
/// missing method or field.
pub fn require_api(level : Int) -> Unit raise JniError {
  let have = jni_device_api()
  if have < level {
    raise api_error(level, have)
  }
}

///|
let m_unsupported_new : MemberCell = MemberCell::make(
  b"java/lang/UnsupportedOperationException",
  b"<init>",
  b"(Ljava/lang/String;)V",
  false,
)

///|
let unavailable_refs : Array[JWeak] = []

///|
fn tag_unavailable(ex : JObject) -> Unit {
  let mut i = unavailable_refs.length() - 1
  while i >= 0 {
    if weak_cleared(unavailable_refs[i]) {
      ignore(unavailable_refs.remove(i))
    }
    i = i - 1
  }
  unavailable_refs.push(JWeak::new(ex))
}

///|
fn is_tagged_unavailable(ex : JObject) -> Bool {
  let mut found = false
  let mut i = unavailable_refs.length() - 1
  while i >= 0 {
    match unavailable_refs[i].upgrade() {
      Some(obj) =>
        if obj == ex {
          found = true
        }
      None => ignore(unavailable_refs.remove(i))
    }
    i = i - 1
  }
  found
}

///|
fn api_error(level : Int, have : Int) -> JniError {
  let text = "requires API \{level}, device is \{have}"
  match jstring(text) {
    None => Missing
    Some(msg) => {
      let args = m_unsupported_new.borrow_args(1)
      args.set_obj(0, msg)
      let made = m_unsupported_new.invoke_new(args)
      m_unsupported_new.release_args()
      keepalive(msg)
      match made {
        Some(ex) => {
          tag_unavailable(ex)
          Exception(ex)
        }
        None => Missing
      }
    }
  }
}
