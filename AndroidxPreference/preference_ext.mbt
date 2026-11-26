///|
/// - **Overlay**: builder-values

///|
/// Return the default `SharedPreferences` instance via AndroidX `PreferenceManager`,
/// raising `JniError::unavailable()` cleanly on host.
pub fn[C : @AndroidContent.IsContext] PreferenceManager::default_preferences(
  context : C,
) -> @AndroidContent.SharedPreferences? raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let out = PreferenceManager::get_default_shared_preferences(context)
  @JniRuntime.check_jni()
  out
}

///|
/// Read a `String` from the app's default `SharedPreferences`, or `default` when absent.
pub fn[C : @AndroidContent.IsContext] default_prefs_get_string(
  context : C,
  key : String,
  default~ : String? = None,
) -> String? raise @JniRuntime.JniError {
  match PreferenceManager::default_preferences(context) {
    Some(prefs) => {
      let out = prefs.get_string(key, default)
      @JniRuntime.check_jni()
      out
    }
    None => default
  }
}

///|
/// Write a `String` into the app's default `SharedPreferences` (`apply()`).
pub fn[C : @AndroidContent.IsContext] default_prefs_set_string(
  context : C,
  key : String,
  value : String,
) -> Unit raise @JniRuntime.JniError {
  match PreferenceManager::default_preferences(context) {
    Some(prefs) =>
      prefs.edit_with(fn(ed) { ignore(ed.put_string(key, Some(value))) })
    None => raise @JniRuntime.Missing
  }
}
