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
  on_back_pressed_handled : (JObject) -> Bool
  on_configuration_changed_with : (JObject, JObject) -> Unit
  on_save_instance_state : (JObject, JObject) -> Unit
  on_restore_instance_state : (JObject, JObject) -> Unit
  on_activity_result : (JObject, Int32, Int32, JObject?) -> Unit
  on_request_permissions_result : (JObject, Int32, JObject, JObject) -> Unit
  on_new_intent : (JObject, JObject?) -> Unit
  on_window_focus_changed : (JObject, Bool) -> Unit
  on_trim_memory : (JObject, Int32) -> Unit
  on_key_down : (JObject, Int32, JObject) -> Bool
  on_key_up : (JObject, Int32, JObject) -> Bool
  dispatch_key_event : (JObject, JObject) -> Bool
  on_low_memory : (JObject) -> Unit
  on_restart : (JObject) -> Unit
}

///|
/// A lifecycle callback that does nothing.
pub fn noop_activity(_activity : JObject) -> Unit {
  ()
}

///|
fn noop_activity_bool(_activity : JObject) -> Bool {
  false
}

///|
fn noop_activity_obj(_activity : JObject, _obj : JObject) -> Unit {
  ()
}

///|
fn noop_activity_opt(_activity : JObject, _obj : JObject?) -> Unit {
  ()
}

///|
fn noop_activity_result(
  _activity : JObject,
  _req : Int32,
  _res : Int32,
  _data : JObject?,
) -> Unit {
  ()
}

///|
fn noop_activity_perms(
  _activity : JObject,
  _req : Int32,
  _perms : JObject,
  _grants : JObject,
) -> Unit {
  ()
}

///|
fn noop_activity_bool_arg(_activity : JObject, _flag : Bool) -> Unit {
  ()
}

///|
fn noop_activity_int_arg(_activity : JObject, _val : Int32) -> Unit {
  ()
}

///|
fn noop_activity_key(
  _activity : JObject,
  _code : Int32,
  _event : JObject,
) -> Bool {
  false
}

///|
fn noop_activity_key_event(_activity : JObject, _event : JObject) -> Bool {
  false
}

///|
/// A `Life` from positional callbacks (compatible with earlier 8-arg callers) plus optional handlers.
/// `@AndroidApp.life` has typed labelled defaults for all handlers.
pub fn life(
  on_create : (JObject) -> Unit,
  on_start : (JObject) -> Unit,
  on_resume : (JObject) -> Unit,
  on_pause : (JObject) -> Unit,
  on_stop : (JObject) -> Unit,
  on_destroy : (JObject) -> Unit,
  on_configuration_changed : (JObject) -> Unit,
  on_back_pressed : (JObject) -> Unit,
  on_back_pressed_handled~ : (JObject) -> Bool = noop_activity_bool,
  on_configuration_changed_with~ : (JObject, JObject) -> Unit = noop_activity_obj,
  on_save_instance_state~ : (JObject, JObject) -> Unit = noop_activity_obj,
  on_restore_instance_state~ : (JObject, JObject) -> Unit = noop_activity_obj,
  on_activity_result~ : (JObject, Int32, Int32, JObject?) -> Unit = noop_activity_result,
  on_request_permissions_result~ : (JObject, Int32, JObject, JObject) -> Unit = noop_activity_perms,
  on_new_intent~ : (JObject, JObject?) -> Unit = noop_activity_opt,
  on_window_focus_changed~ : (JObject, Bool) -> Unit = noop_activity_bool_arg,
  on_trim_memory~ : (JObject, Int32) -> Unit = noop_activity_int_arg,
  on_key_down~ : (JObject, Int32, JObject) -> Bool = noop_activity_key,
  on_key_up~ : (JObject, Int32, JObject) -> Bool = noop_activity_key,
  dispatch_key_event~ : (JObject, JObject) -> Bool = noop_activity_key_event,
  on_low_memory~ : (JObject) -> Unit = noop_activity,
  on_restart~ : (JObject) -> Unit = noop_activity,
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
    on_back_pressed_handled,
    on_configuration_changed_with,
    on_save_instance_state,
    on_restore_instance_state,
    on_activity_result,
    on_request_permissions_result,
    on_new_intent,
    on_window_focus_changed,
    on_trim_memory,
    on_key_down,
    on_key_up,
    dispatch_key_event,
    on_low_memory,
    on_restart,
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
            match adopt_object(jni_life_obj(0)) {
              Some(cfg) => (life.on_configuration_changed_with)(activity, cfg)
              None => ()
            }
          } else if kind == 7 {
            run_life(life.on_back_pressed, activity)
            if (life.on_back_pressed_handled)(activity) {
              jni_life_set_handled(1)
            }
          } else if kind == 8 {
            match adopt_object(jni_life_obj(0)) {
              Some(bundle) => (life.on_save_instance_state)(activity, bundle)
              None => ()
            }
          } else if kind == 9 {
            match adopt_object(jni_life_obj(0)) {
              Some(bundle) => (life.on_restore_instance_state)(activity, bundle)
              None => ()
            }
          } else if kind == 10 {
            (life.on_activity_result)(
              activity,
              jni_life_i32(0),
              jni_life_i32(1),
              adopt_object(jni_life_obj(0)),
            )
          } else if kind == 11 {
            match
              (adopt_object(jni_life_obj(0)), adopt_object(jni_life_obj(1))) {
              (Some(perms), Some(grants)) =>
                (life.on_request_permissions_result)(
                  activity,
                  jni_life_i32(0),
                  perms,
                  grants,
                )
              _ => ()
            }
          } else if kind == 12 {
            (life.on_new_intent)(activity, adopt_object(jni_life_obj(0)))
          } else if kind == 13 {
            (life.on_window_focus_changed)(activity, jni_life_i32(0) != 0)
          } else if kind == 14 {
            (life.on_trim_memory)(activity, jni_life_i32(0))
          } else if kind == 15 {
            match adopt_object(jni_life_obj(0)) {
              Some(ev) =>
                if (life.on_key_down)(activity, jni_life_i32(0), ev) {
                  jni_life_set_handled(1)
                }
              None => ()
            }
          } else if kind == 16 {
            match adopt_object(jni_life_obj(0)) {
              Some(ev) =>
                if (life.on_key_up)(activity, jni_life_i32(0), ev) {
                  jni_life_set_handled(1)
                }
              None => ()
            }
          } else if kind == 17 {
            match adopt_object(jni_life_obj(0)) {
              Some(ev) =>
                if (life.dispatch_key_event)(activity, ev) {
                  jni_life_set_handled(1)
                }
              None => ()
            }
          } else if kind == 18 {
            run_life(life.on_low_memory, activity)
          } else if kind == 19 {
            run_life(life.on_restart, activity)
          }
        }
      }
  }
}

///|
/// Process-wide `mbt.runtime.MbtApplication` callbacks (runs on cold process
/// launch even when Android/Wear OS starts a `Service`, `BroadcastReceiver`,
/// `Worker`, or `TileService` without launching `MbtActivity`).
priv struct AppLifeBox {
  on_attach_base_context : (JObject) -> Unit
  on_create : (JObject) -> Unit
  on_trim_memory : (JObject, Int32) -> Unit
  on_low_memory : (JObject) -> Unit
  on_configuration_changed : (JObject, JObject) -> Unit
}

///|
let app_life_box : @ref.Ref[AppLifeBox?] = @ref.Ref(None)

///|
fn fire_app_life() -> Unit {
  let kind = jni_app_life_kind()
  match adopt_object(jni_app_life_self()) {
    None => ()
    Some(app_obj) =>
      match app_life_box.val {
        None => ()
        Some(box) =>
          if kind == 0 {
            (box.on_attach_base_context)(app_obj)
          } else if kind == 1 {
            (box.on_create)(app_obj)
          } else if kind == 2 {
            (box.on_trim_memory)(app_obj, jni_app_life_i32())
          } else if kind == 3 {
            (box.on_low_memory)(app_obj)
          } else if kind == 4 {
            match adopt_object(jni_app_life_obj()) {
              Some(cfg) => (box.on_configuration_changed)(app_obj, cfg)
              None => ()
            }
          }
      }
  }
}

///|
/// Registers process-wide `mbt.runtime.MbtApplication` lifecycle hooks.
/// Suitable for initializing WorkManager/Wear OS services, channels, and
/// subclass factories on cold process startup before any Activity runs.
pub fn on_application(
  on_attach_base_context~ : (JObject) -> Unit = noop_activity,
  on_create~ : (JObject) -> Unit = noop_activity,
  on_trim_memory~ : (JObject, Int32) -> Unit = noop_activity_int_arg,
  on_low_memory~ : (JObject) -> Unit = noop_activity,
  on_configuration_changed~ : (JObject, JObject) -> Unit = noop_activity_obj,
) -> Unit {
  app_life_box.val = Some({
    on_attach_base_context,
    on_create,
    on_trim_memory,
    on_low_memory,
    on_configuration_changed,
  })
  jni_set_app_life(fn(call) { call() }, fire_app_life)
}

///|
extern "C" fn jni_app_life_kind() -> Int32 = "jni_app_life_kind"

///|
extern "C" fn jni_app_life_self() -> NullableObject = "jni_app_life_self"

///|
extern "C" fn jni_app_life_i32() -> Int32 = "jni_app_life_i32"

///|
extern "C" fn jni_app_life_obj() -> NullableObject = "jni_app_life_obj"

///|
#borrow(closure)
extern "C" fn jni_set_app_life(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_set_app_life"

///|
/// Installs `life` as the process-wide `MbtActivity` callbacks.
pub fn app(life : Life) -> Unit {
  life_box.val = Some({ life, })
  jni_set_life(fn(call) { call() }, fire_life)
}

///|
extern "C" fn jni_life_kind() -> Int32 = "jni_life_kind"

///|
extern "C" fn jni_life_self() -> NullableObject = "jni_life_self"

///|
extern "C" fn jni_life_i32(index : Int32) -> Int32 = "jni_life_i32"

///|
extern "C" fn jni_life_obj(index : Int32) -> NullableObject = "jni_life_obj"

///|
extern "C" fn jni_life_set_handled(handled : Int32) -> Unit = "jni_life_set_handled"

///|
#borrow(closure)
extern "C" fn jni_set_life(
  invoke : FuncRef[(() -> Unit) -> Unit],
  closure : () -> Unit,
) -> Unit = "jni_set_life"

///|
extern "C" fn jni_host_handles() -> Int32 = "jni_host_handles"

///|
/// Pinned host closures (lifecycle, adapters). For leak tests.
pub fn host_handles() -> Int32 {
  jni_host_handles()
}

///|
priv struct AdapterBox {
  get_count : () -> Int32
  get_item : (Int32) -> JObject?
  get_item_id : (Int32) -> Int64
  get_view : (Int32, JObject?, JObject?) -> JObject?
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
  get_count : () -> Int32,
  get_item : (Int32) -> JObject?,
  get_item_id : (Int32) -> Int64,
  get_view : (Int32, JObject?, JObject?) -> JObject?,
) -> JObject? {
  let box : AdapterBox = { get_count, get_item, get_item_id, get_view, }
  let handle = jni_pin_adapter(fn(call) { call() }, fn() { fire_adapter(box) })
  adopt_object(jni_new_adapter(handle))
}

///|
extern "C" fn jni_adapter_op() -> Int32 = "jni_adapter_op"

///|
extern "C" fn jni_adapter_index() -> Int32 = "jni_adapter_index"

///|
extern "C" fn jni_adapter_arg(index : Int32) -> NullableObject = "jni_adapter_arg"

///|
extern "C" fn jni_adapter_set_i32(value : Int32) -> Unit = "jni_adapter_set_i32"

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
