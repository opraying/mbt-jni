///|
/// Process-wide activity callbacks. `app` pins one closure. `MbtActivity.onDestroy`
/// drops it, so a destroyed activity does not keep the MoonBit closure alive.
///
/// The generated class is `mbt.runtime.MbtActivity`. The manifest names that class.
/// There is no Java source for it.

///|
/// Activity lifecycle callbacks for `app`. `@AndroidApp.life` builds one with labelled defaults.
pub struct Life {
  on_create : (JObject) -> Unit
  on_start : (JObject) -> Unit
  on_resume : (JObject) -> Unit
  on_pause : (JObject) -> Unit
  on_stop : (JObject) -> Unit
  on_destroy : (JObject) -> Unit
  on_configuration_changed : (JObject) -> Unit
  on_back_pressed : (JObject) -> Unit
}

///|
/// A lifecycle callback that does nothing.
pub fn noop_activity(_activity : JObject) -> Unit {
  ()
}

///|
/// A `Life` from positional callbacks. `@AndroidApp.life` has labelled defaults.
pub fn life(
  on_create : (JObject) -> Unit,
  on_start : (JObject) -> Unit,
  on_resume : (JObject) -> Unit,
  on_pause : (JObject) -> Unit,
  on_stop : (JObject) -> Unit,
  on_destroy : (JObject) -> Unit,
  on_configuration_changed : (JObject) -> Unit,
  on_back_pressed : (JObject) -> Unit,
) -> Life {
  {
    on_create,
    on_start,
    on_resume,
    on_pause,
    on_stop,
    on_destroy,
    on_configuration_changed,
    on_back_pressed,
  }
}

///|
priv struct LifeBox {
  life : Life
}

///|
let life_box : @ref.Ref[LifeBox?] = @ref.Ref(None)

///|
fn run_life(f : (JObject) -> Unit, activity : JObject) -> Unit {
  f(activity)
}

///|
fn fire_life() -> Unit {
  let kind = jni_life_kind()
  match adopt_object(jni_life_self()) {
    None => ()
    Some(activity) =>
      match life_box.val {
        None => ()
        Some(box) => {
          let life = box.life
          if kind == 0 {
            run_life(life.on_create, activity)
          } else if kind == 1 {
            run_life(life.on_start, activity)
          } else if kind == 2 {
            run_life(life.on_resume, activity)
          } else if kind == 3 {
            run_life(life.on_pause, activity)
          } else if kind == 4 {
            run_life(life.on_stop, activity)
          } else if kind == 5 {
            run_life(life.on_destroy, activity)
          } else if kind == 6 {
            run_life(life.on_configuration_changed, activity)
          } else if kind == 7 {
            run_life(life.on_back_pressed, activity)
          }
        }
      }
  }
}

///|
/// Installs `life` as the process-wide `MbtActivity` callbacks.
pub fn app(life : Life) -> Unit {
  life_box.val = Some({ life, })
  jni_set_life(fn(call) { call() }, fire_life)
}

///|
extern "C" fn jni_life_kind() -> Int = "jni_life_kind"

///|
extern "C" fn jni_life_self() -> NullableObject = "jni_life_self"

///|
#borrow(closure)
extern "C" fn jni_set_life(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_set_life"

///|
extern "C" fn jni_host_handles() -> Int = "jni_host_handles"

///|
/// Pinned host closures (lifecycle, adapters). For leak tests.
pub fn host_handles() -> Int {
  jni_host_handles()
}

///|
priv struct AdapterBox {
  get_count : () -> Int
  get_item : (Int) -> JObject?
  get_item_id : (Int) -> Int64
  get_view : (Int, JObject?, JObject?) -> JObject?
}

///|
fn fire_adapter(box : AdapterBox) -> Unit {
  let op = jni_adapter_op()
  let index = jni_adapter_index()
  if op == 0 {
    let count = box.get_count
    jni_adapter_set_i32(count())
  } else if op == 1 {
    let item = box.get_item
    set_adapter_obj(item(index))
  } else if op == 2 {
    let item_id = box.get_item_id
    jni_adapter_set_i64(item_id(index))
  } else {
    let view = box.get_view
    let convert = adopt_object(jni_adapter_arg(0))
    let parent = adopt_object(jni_adapter_arg(1))
    set_adapter_obj(view(index, convert, parent))
  }
}

///|
/// A `mbt.runtime.MbtAdapter` (an `android.widget.BaseAdapter`) that calls these closures.
/// Free it with `release_adapter`.
pub fn base_adapter(
  get_count : () -> Int,
  get_item : (Int) -> JObject?,
  get_item_id : (Int) -> Int64,
  get_view : (Int, JObject?, JObject?) -> JObject?,
) -> JObject? {
  let box : AdapterBox = { get_count, get_item, get_item_id, get_view }
  let handle = jni_pin_adapter(fn(call) { call() }, fn() { fire_adapter(box) })
  adopt_object(jni_new_adapter(handle))
}

///|
extern "C" fn jni_adapter_op() -> Int = "jni_adapter_op"

///|
extern "C" fn jni_adapter_index() -> Int = "jni_adapter_index"

///|
extern "C" fn jni_adapter_arg(index : Int) -> NullableObject = "jni_adapter_arg"

///|
extern "C" fn jni_adapter_set_i32(value : Int) -> Unit = "jni_adapter_set_i32"

///|
extern "C" fn jni_adapter_set_i64(value : Int64) -> Unit = "jni_adapter_set_i64"

///|
#borrow(value)
extern "C" fn jni_adapter_set_obj(value : JObject) -> Unit = "jni_adapter_set_obj"

///|
fn set_adapter_obj(value : JObject?) -> Unit {
  match value {
    Some(obj) => {
      jni_adapter_set_obj(obj)
      let _hold = obj
      ignore(_hold)
    }
    None => jni_adapter_set_obj(jni_null_object())
  }
}

///|
#borrow(closure)
extern "C" fn jni_pin_adapter(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Int64 = "jni_pin_adapter"

///|
extern "C" fn jni_new_adapter(handle : Int64) -> NullableObject = "jni_new_adapter"

///|
/// Unpins the closures of an adapter from `base_adapter`.
pub fn release_adapter(adapter : JObject) -> Unit {
  jni_release_adapter(adapter)
}

///|
#borrow(adapter)
extern "C" fn jni_release_adapter(adapter : JObject) -> Unit = "jni_release_adapter"
