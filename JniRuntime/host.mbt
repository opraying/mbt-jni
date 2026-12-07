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
const ASYNC_REQ_CODE_MIN : Int32 = 0x5F00

///|
const ASYNC_REQ_CODE_MAX : Int32 = 0x7EFF

///|
let next_async_req_code : @ref.Ref[Int32] = @ref.Ref(ASYNC_REQ_CODE_MIN)

///|
let pending_activity_results : @ref.Ref[Map[Int32, (Int32, JObject?) -> Unit]?] = @ref.Ref(
  None,
)

///|
let pending_permission_results : @ref.Ref[
  Map[Int32, (JObject, JObject) -> Unit]?,
] = @ref.Ref(None)

///|
fn activity_results_contains(code : Int32) -> Bool {
  match pending_activity_results.val {
    Some(m) => m.contains(code)
    None => false
  }
}

///|
fn permission_results_contains(code : Int32) -> Bool {
  match pending_permission_results.val {
    Some(m) => m.contains(code)
    None => false
  }
}

///|
fn alloc_async_req_code() -> Int32 {
  let span = ASYNC_REQ_CODE_MAX - ASYNC_REQ_CODE_MIN + 1
  let mut tries = 0
  while tries < span {
    let code = next_async_req_code.val
    next_async_req_code.val = if code >= ASYNC_REQ_CODE_MAX {
      ASYNC_REQ_CODE_MIN
    } else {
      code + 1
    }
    if !activity_results_contains(code) && !permission_results_contains(code) {
      return code
    }
    tries = tries + 1
  }
  let fallback = next_async_req_code.val
  next_async_req_code.val = if fallback >= ASYNC_REQ_CODE_MAX {
    ASYNC_REQ_CODE_MIN
  } else {
    fallback + 1
  }
  fallback
}

///|
/// Register a one-shot waiter for `MbtActivity.onActivityResult` and return
/// a fresh positive 16-bit request code (`0x5F00 .. 0x7EFF`).
pub fn alloc_activity_result_waiter(
  on_done : (Int32, JObject?) -> Unit,
) -> Int32 {
  let code = alloc_async_req_code()
  let m = match pending_activity_results.val {
    Some(existing) => existing
    None => {
      let created : Map[Int32, (Int32, JObject?) -> Unit] = Map([])
      pending_activity_results.val = Some(created)
      created
    }
  }
  m[code] = on_done
  code
}

///|
/// Remove a pending `onActivityResult` waiter if it has not yet completed.
pub fn cancel_activity_result_waiter(request_code : Int32) -> Unit {
  match pending_activity_results.val {
    Some(m) => m.remove(request_code)
    None => ()
  }
}

///|
/// Dispatch an `onActivityResult` payload to a registered waiter, returning
/// `true` if `request_code` matched an active waiter.
pub fn dispatch_activity_result_host(
  request_code : Int32,
  result_code : Int32,
  data : JObject?,
) -> Bool {
  match pending_activity_results.val {
    None => false
    Some(m) =>
      match m.get(request_code) {
        Some(cb) => {
          m.remove(request_code)
          cb(result_code, data)
          true
        }
        None => false
      }
  }
}

///|
/// Register a one-shot waiter for `MbtActivity.onRequestPermissionsResult` and
/// return a fresh positive 16-bit request code (`0x5F00 .. 0x7EFF`).
pub fn alloc_permission_result_waiter(
  on_done : (JObject, JObject) -> Unit,
) -> Int32 {
  let code = alloc_async_req_code()
  let m = match pending_permission_results.val {
    Some(existing) => existing
    None => {
      let created : Map[Int32, (JObject, JObject) -> Unit] = Map([])
      pending_permission_results.val = Some(created)
      created
    }
  }
  m[code] = on_done
  code
}

///|
/// Remove a pending `onRequestPermissionsResult` waiter if it has not yet
/// completed.
pub fn cancel_permission_result_waiter(request_code : Int32) -> Unit {
  match pending_permission_results.val {
    Some(m) => m.remove(request_code)
    None => ()
  }
}

///|
/// Dispatch an `onRequestPermissionsResult` payload to a registered waiter,
/// returning `true` if `request_code` matched an active waiter.
pub fn dispatch_permission_result_host(
  request_code : Int32,
  permissions : JObject,
  grant_results : JObject,
) -> Bool {
  match pending_permission_results.val {
    None => false
    Some(m) =>
      match m.get(request_code) {
        Some(cb) => {
          m.remove(request_code)
          cb(permissions, grant_results)
          true
        }
        None => false
      }
  }
}

///|
fn run_life(f : (JObject) -> Unit, activity : JObject) -> Unit {
  f(activity)
}

///|
#inline(never)
fn dispatch_life_event(life : Life, kind : Int32, activity : JObject) -> Unit {
  match kind {
    0 => run_life(life.on_create, activity)
    1 => run_life(life.on_start, activity)
    2 => run_life(life.on_resume, activity)
    3 => run_life(life.on_pause, activity)
    4 => run_life(life.on_stop, activity)
    5 => run_life(life.on_destroy, activity)
    6 => {
      run_life(life.on_configuration_changed, activity)
      match adopt_object(jni_life_obj(0)) {
        Some(cfg) => (life.on_configuration_changed_with)(activity, cfg)
        None => ()
      }
    }
    7 => {
      run_life(life.on_back_pressed, activity)
      if (life.on_back_pressed_handled)(activity) {
        jni_life_set_handled(1)
      }
    }
    8 =>
      match adopt_object(jni_life_obj(0)) {
        Some(bundle) => (life.on_save_instance_state)(activity, bundle)
        None => ()
      }
    9 =>
      match adopt_object(jni_life_obj(0)) {
        Some(bundle) => (life.on_restore_instance_state)(activity, bundle)
        None => ()
      }
    12 => (life.on_new_intent)(activity, adopt_object(jni_life_obj(0)))
    13 => (life.on_window_focus_changed)(activity, jni_life_i32(0) != 0)
    14 => (life.on_trim_memory)(activity, jni_life_i32(0))
    15 =>
      match adopt_object(jni_life_obj(0)) {
        Some(ev) =>
          if (life.on_key_down)(activity, jni_life_i32(0), ev) {
            jni_life_set_handled(1)
          }
        None => ()
      }
    16 =>
      match adopt_object(jni_life_obj(0)) {
        Some(ev) =>
          if (life.on_key_up)(activity, jni_life_i32(0), ev) {
            jni_life_set_handled(1)
          }
        None => ()
      }
    17 =>
      match adopt_object(jni_life_obj(0)) {
        Some(ev) =>
          if (life.dispatch_key_event)(activity, ev) {
            jni_life_set_handled(1)
          }
        None => ()
      }
    18 => run_life(life.on_low_memory, activity)
    19 => run_life(life.on_restart, activity)
    _ => ()
  }
}

///|
fn fire_life() -> Unit {
  let kind = jni_life_kind()
  match adopt_object(jni_life_self()) {
    None => ()
    Some(activity) => {
      if kind == 10 {
        let req_code = jni_life_i32(0)
        let res_code = jni_life_i32(1)
        let data = adopt_object(jni_life_obj(0))
        if dispatch_activity_result_host(req_code, res_code, data) {
          return
        }
        match life_box.val {
          Some(box) =>
            (box.life.on_activity_result)(activity, req_code, res_code, data)
          None => ()
        }
        return
      }
      if kind == 11 {
        let req_code = jni_life_i32(0)
        match (adopt_object(jni_life_obj(0)), adopt_object(jni_life_obj(1))) {
          (Some(perms), Some(grants)) => {
            if dispatch_permission_result_host(req_code, perms, grants) {
              return
            }
            match life_box.val {
              Some(box) =>
                (box.life.on_request_permissions_result)(
                  activity, req_code, perms, grants,
                )
              None => ()
            }
          }
          _ => ()
        }
        return
      }
      match life_box.val {
        None => ()
        Some(box) => dispatch_life_event(box.life, kind, activity)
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
          match kind {
            0 => (box.on_attach_base_context)(app_obj)
            1 => (box.on_create)(app_obj)
            2 => (box.on_trim_memory)(app_obj, jni_app_life_i32())
            3 => (box.on_low_memory)(app_obj)
            4 =>
              match adopt_object(jni_app_life_obj()) {
                Some(cfg) => (box.on_configuration_changed)(app_obj, cfg)
                None => ()
              }
            _ => ()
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
  if handle == 0L {
    return None
  }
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
    None => jni_adapter_set_obj(null_object())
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
