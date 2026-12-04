///|
fn boom() -> Int32 {
  let xs = [1]
  xs[3]
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  @JniRuntime.set_crash_log_path(
    activity.files_dir().absolute_path() + "/last_crash.json",
  )
  ignore(boom())
}

///|
fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build))
}
