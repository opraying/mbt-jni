///|
let save_body : @ref.Ref[(JObject) -> Unit] = @ref.Ref(fn(_) { () })

///|
let restore_body : @ref.Ref[(JObject) -> Unit] = @ref.Ref(fn(_) { () })

///|
fn fire_save() -> Unit {
  match adopt_object(jni_state_bundle()) {
    None => ()
    Some(bundle) => (save_body.val)(bundle)
  }
}

///|
fn fire_restore() -> Unit {
  match adopt_object(jni_state_bundle()) {
    None => ()
    Some(bundle) => (restore_body.val)(bundle)
  }
}

///|
/// `save` runs from `onSaveInstanceState`. `restore` runs after MoonBit init
/// and before the activity `on_create` callback, so `Ref`s are filled first.
pub fn set_state_hooks(
  save : (JObject) -> Unit,
  restore : (JObject) -> Unit,
) -> Unit {
  save_body.val = save
  restore_body.val = restore
  jni_set_state_hooks(
    fn(call) { call() },
    fire_save,
    fn(call) { call() },
    fire_restore,
  )
}

///|
#borrow(save_closure, restore_closure)
extern "C" fn jni_set_state_hooks(
  save_invoke : FuncRef[(() -> Unit) -> Unit],
  save_closure : () -> Unit,
  restore_invoke : FuncRef[(() -> Unit) -> Unit],
  restore_closure : () -> Unit,
) -> Unit = "jni_set_state_hooks"

///|
extern "C" fn jni_state_bundle() -> NullableObject = "jni_state_bundle"

///|
/// `Bundle.putString(key, value)`.
pub fn bundle_put_string(
  bundle : JObject,
  key : String,
  value : String,
) -> Unit {
  jni_bundle_put_string(bundle, key, value)
}

///|
/// `Bundle.containsKey(key)`.
pub fn bundle_has(bundle : JObject, key : String) -> Bool {
  jni_bundle_has(bundle, key) != 0
}

///|
/// `Bundle.getString(key)`. The Java default (`""`, `0`, `false`, `0.0`) when absent.
pub fn bundle_get_string(bundle : JObject, key : String) -> String {
  jni_bundle_get_string(bundle, key)
}

///|
/// `Bundle.putInt(key, value)`.
pub fn bundle_put_int(bundle : JObject, key : String, value : Int32) -> Unit {
  jni_bundle_put_int(bundle, key, value)
}

///|
/// `Bundle.getInt(key)`. The Java default (`""`, `0`, `false`, `0.0`) when absent.
pub fn bundle_get_int(bundle : JObject, key : String) -> Int32 {
  jni_bundle_get_int(bundle, key)
}

///|
/// `Bundle.putBoolean(key, value)`.
pub fn bundle_put_bool(bundle : JObject, key : String, value : Bool) -> Unit {
  jni_bundle_put_bool(bundle, key, if value { 1 } else { 0 })
}

///|
/// `Bundle.getBoolean(key)`. The Java default (`""`, `0`, `false`, `0.0`) when absent.
pub fn bundle_get_bool(bundle : JObject, key : String) -> Bool {
  jni_bundle_get_bool(bundle, key) != 0
}

///|
/// `Bundle.putDouble(key, value)`.
pub fn bundle_put_double(
  bundle : JObject,
  key : String,
  value : Double,
) -> Unit {
  jni_bundle_put_double(bundle, key, value)
}

///|
/// `Bundle.getDouble(key)`. The Java default (`""`, `0`, `false`, `0.0`) when absent.
pub fn bundle_get_double(bundle : JObject, key : String) -> Double {
  jni_bundle_get_double(bundle, key)
}

///|
#borrow(bundle, key, value)
extern "C" fn jni_bundle_put_string(
  bundle : JObject,
  key : String,
  value : String,
) -> Unit = "jni_bundle_put_string"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_has(bundle : JObject, key : String) -> Int32 = "jni_bundle_has"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_get_string(bundle : JObject, key : String) -> String = "jni_bundle_get_string"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_put_int(
  bundle : JObject,
  key : String,
  value : Int32,
) -> Unit = "jni_bundle_put_int"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_get_int(bundle : JObject, key : String) -> Int32 = "jni_bundle_get_int"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_put_bool(
  bundle : JObject,
  key : String,
  value : Int32,
) -> Unit = "jni_bundle_put_bool"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_get_bool(bundle : JObject, key : String) -> Int32 = "jni_bundle_get_bool"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_put_double(
  bundle : JObject,
  key : String,
  value : Double,
) -> Unit = "jni_bundle_put_double"

///|
#borrow(bundle, key)
extern "C" fn jni_bundle_get_double(bundle : JObject, key : String) -> Double = "jni_bundle_get_double"
