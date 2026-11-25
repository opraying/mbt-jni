///|
/// - **Overlay**: higher-order

///|
fn noop_life(_activity : Activity) -> Unit {
  ()
}

///|
fn noop_bool(_activity : Activity) -> Bool {
  false
}

///|
fn noop_config(_activity : Activity, _config : @AndroidContentRes.Configuration) -> Unit {
  ()
}

///|
fn noop_bundle(_activity : Activity, _bundle : @AndroidOs.Bundle) -> Unit {
  ()
}

///|
fn noop_result(
  _activity : Activity,
  _request_code : Int,
  _result_code : Int,
  _data : @AndroidContent.Intent?,
) -> Unit {
  ()
}

///|
fn noop_perms(
  _activity : Activity,
  _request_code : Int,
  _permissions : @JniRuntime.JObjectArray[@JavaLang.JString],
  _grant_results : @JniRuntime.JIntArray,
) -> Unit {
  ()
}

///|
fn noop_intent(_activity : Activity, _intent : @AndroidContent.Intent?) -> Unit {
  ()
}

///|
fn noop_focus(_activity : Activity, _has_focus : Bool) -> Unit {
  ()
}

///|
fn noop_int(_activity : Activity, _value : Int) -> Unit {
  ()
}

///|
fn noop_key(_activity : Activity, _key_code : Int, _event : @AndroidView.KeyEvent) -> Bool {
  false
}

///|
fn noop_key_event(_activity : Activity, _event : @AndroidView.KeyEvent) -> Bool {
  false
}

///|
/// Activity callbacks. Omitted ones do nothing.
/// `life(on_create=build)` leaves the rest idle.
pub fn life(
  on_create~ : (Activity) -> Unit = noop_life,
  on_start~ : (Activity) -> Unit = noop_life,
  on_resume~ : (Activity) -> Unit = noop_life,
  on_pause~ : (Activity) -> Unit = noop_life,
  on_stop~ : (Activity) -> Unit = noop_life,
  on_destroy~ : (Activity) -> Unit = noop_life,
  on_configuration_changed~ : (Activity) -> Unit = noop_life,
  on_back_pressed~ : (Activity) -> Unit = noop_life,
  on_back_pressed_handled? : (Activity) -> Bool = noop_bool,
  on_configuration_changed_with? : (Activity, @AndroidContentRes.Configuration) -> Unit = noop_config,
  on_save_instance_state? : (Activity, @AndroidOs.Bundle) -> Unit = noop_bundle,
  on_restore_instance_state? : (Activity, @AndroidOs.Bundle) -> Unit = noop_bundle,
  on_activity_result? : (Activity, Int, Int, @AndroidContent.Intent?) -> Unit = noop_result,
  on_request_permissions_result? : (
    Activity,
    Int,
    @JniRuntime.JObjectArray[@JavaLang.JString],
    @JniRuntime.JIntArray,
  ) -> Unit = noop_perms,
  on_new_intent? : (Activity, @AndroidContent.Intent?) -> Unit = noop_intent,
  on_window_focus_changed? : (Activity, Bool) -> Unit = noop_focus,
  on_trim_memory? : (Activity, Int) -> Unit = noop_int,
  on_key_down? : (Activity, Int, @AndroidView.KeyEvent) -> Bool = noop_key,
  on_key_up? : (Activity, Int, @AndroidView.KeyEvent) -> Bool = noop_key,
  dispatch_key_event? : (Activity, @AndroidView.KeyEvent) -> Bool = noop_key_event,
  on_low_memory? : (Activity) -> Unit = noop_life,
  on_restart? : (Activity) -> Unit = noop_life,
) -> @JniRuntime.Life {
  @JniRuntime.life(
    fn(obj) { on_create(Activity::from_jobject(obj)) },
    fn(obj) { on_start(Activity::from_jobject(obj)) },
    fn(obj) { on_resume(Activity::from_jobject(obj)) },
    fn(obj) { on_pause(Activity::from_jobject(obj)) },
    fn(obj) { on_stop(Activity::from_jobject(obj)) },
    fn(obj) { on_destroy(Activity::from_jobject(obj)) },
    fn(obj) { on_configuration_changed(Activity::from_jobject(obj)) },
    fn(obj) { on_back_pressed(Activity::from_jobject(obj)) },
    on_back_pressed_handled=fn(obj) {
      on_back_pressed_handled(Activity::from_jobject(obj))
    },
    on_configuration_changed_with=fn(obj, cfg) {
      on_configuration_changed_with(
        Activity::from_jobject(obj),
        @AndroidContentRes.Configuration::from_jobject(cfg),
      )
    },
    on_save_instance_state=fn(obj, bundle) {
      on_save_instance_state(
        Activity::from_jobject(obj),
        @AndroidOs.Bundle::from_jobject(bundle),
      )
    },
    on_restore_instance_state=fn(obj, bundle) {
      on_restore_instance_state(
        Activity::from_jobject(obj),
        @AndroidOs.Bundle::from_jobject(bundle),
      )
    },
    on_activity_result=fn(obj, req, res, data) {
      on_activity_result(
        Activity::from_jobject(obj),
        req,
        res,
        data.map(@AndroidContent.Intent::from_jobject),
      )
    },
    on_request_permissions_result=fn(obj, req, perms, grants) {
      on_request_permissions_result(
        Activity::from_jobject(obj),
        req,
        @JniRuntime.JObjectArray::from_jobject(perms),
        @JniRuntime.JIntArray::from_jobject(grants),
      )
    },
    on_new_intent=fn(obj, intent) {
      on_new_intent(
        Activity::from_jobject(obj),
        intent.map(@AndroidContent.Intent::from_jobject),
      )
    },
    on_window_focus_changed=fn(obj, focus) {
      on_window_focus_changed(Activity::from_jobject(obj), focus)
    },
    on_trim_memory=fn(obj, level) {
      on_trim_memory(Activity::from_jobject(obj), level)
    },
    on_key_down=fn(obj, code, ev) {
      on_key_down(
        Activity::from_jobject(obj),
        code,
        @AndroidView.KeyEvent::from_jobject(ev),
      )
    },
    on_key_up=fn(obj, code, ev) {
      on_key_up(
        Activity::from_jobject(obj),
        code,
        @AndroidView.KeyEvent::from_jobject(ev),
      )
    },
    dispatch_key_event=fn(obj, ev) {
      dispatch_key_event(
        Activity::from_jobject(obj),
        @AndroidView.KeyEvent::from_jobject(ev),
      )
    },
    on_low_memory=fn(obj) { on_low_memory(Activity::from_jobject(obj)) },
    on_restart=fn(obj) { on_restart(Activity::from_jobject(obj)) },
  )
}

///|
/// Register an Android activity lifecycle handler and enter the runtime dispatch loop.
/// Wraps `@JniRuntime.app(@AndroidApp.life(...))`.
pub fn run_app(
  on_create~ : (Activity) -> Unit = noop_life,
  on_start~ : (Activity) -> Unit = noop_life,
  on_resume~ : (Activity) -> Unit = noop_life,
  on_pause~ : (Activity) -> Unit = noop_life,
  on_stop~ : (Activity) -> Unit = noop_life,
  on_destroy~ : (Activity) -> Unit = noop_life,
) -> Unit {
  @JniRuntime.app(
    life(
      on_create~,
      on_start~,
      on_resume~,
      on_pause~,
      on_stop~,
      on_destroy~,
    ),
  )
}
