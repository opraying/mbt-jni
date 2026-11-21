///|
fn noop_life(_activity : Activity) -> Unit {
  ()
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
  )
}
