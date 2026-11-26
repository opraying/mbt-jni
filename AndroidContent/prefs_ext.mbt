///|
/// - **Overlay**: builder-values

///|
fn[C : IsContext] open_prefs(
  ctx : C,
  name : String,
) -> SharedPreferences raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let c = ctx.as_context()
  let prefs_name = if name == "" {
    c.package_name() + "_preferences"
  } else {
    name
  }
  let prefs = c.get_shared_preferences(prefs_name, Context_MODE_PRIVATE)
  @JniRuntime.check_jni()
  prefs
}

///|
/// Read a `String` preference from `ctx`'s private `SharedPreferences`
/// (defaulting to `<package>_preferences` with `MODE_PRIVATE = 0`), or
/// `default` when absent.
pub fn[C : IsContext] prefs_get_string(
  ctx : C,
  key : String,
  default~ : String? = None,
  name~ : String = "",
) -> String? raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  let out = prefs.get_string(key, default)
  @JniRuntime.check_jni()
  out
}

///|
/// Write a `String` preference to `ctx`'s private `SharedPreferences` (`apply()`).
pub fn[C : IsContext] prefs_set_string(
  ctx : C,
  key : String,
  value : String,
  name~ : String = "",
) -> Unit raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  prefs.edit().put_string(key, Some(value)).apply()
  @JniRuntime.check_jni()
}

///|
/// Read an `Int` preference from `ctx`'s private `SharedPreferences`, or
/// `default` when absent.
pub fn[C : IsContext] prefs_get_int(
  ctx : C,
  key : String,
  default~ : Int32 = 0,
  name~ : String = "",
) -> Int32 raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  let out = prefs.get_int(key, default)
  @JniRuntime.check_jni()
  out
}

///|
/// Write an `Int` preference to `ctx`'s private `SharedPreferences` (`apply()`).
pub fn[C : IsContext] prefs_set_int(
  ctx : C,
  key : String,
  value : Int32,
  name~ : String = "",
) -> Unit raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  prefs.edit().put_int(key, value).apply()
  @JniRuntime.check_jni()
}

///|
/// Read an `Int64` preference from `ctx`'s private `SharedPreferences`, or
/// `default` when absent.
pub fn[C : IsContext] prefs_get_long(
  ctx : C,
  key : String,
  default~ : Int64 = 0L,
  name~ : String = "",
) -> Int64 raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  let out = prefs.get_long(key, default)
  @JniRuntime.check_jni()
  out
}

///|
/// Write an `Int64` preference to `ctx`'s private `SharedPreferences` (`apply()`).
pub fn[C : IsContext] prefs_set_long(
  ctx : C,
  key : String,
  value : Int64,
  name~ : String = "",
) -> Unit raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  prefs.edit().put_long(key, value).apply()
  @JniRuntime.check_jni()
}

///|
/// Read a `Bool` preference from `ctx`'s private `SharedPreferences`, or
/// `default` when absent.
pub fn[C : IsContext] prefs_get_bool(
  ctx : C,
  key : String,
  default~ : Bool = false,
  name~ : String = "",
) -> Bool raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  let out = prefs.get_boolean(key, default)
  @JniRuntime.check_jni()
  out
}

///|
/// Write a `Bool` preference to `ctx`'s private `SharedPreferences` (`apply()`).
pub fn[C : IsContext] prefs_set_bool(
  ctx : C,
  key : String,
  value : Bool,
  name~ : String = "",
) -> Unit raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  prefs.edit().put_boolean(key, value).apply()
  @JniRuntime.check_jni()
}

///|
/// Remove `key` from `ctx`'s private `SharedPreferences` (`apply()`).
pub fn[C : IsContext] prefs_remove(
  ctx : C,
  key : String,
  name~ : String = "",
) -> Unit raise @JniRuntime.JniError {
  let prefs = open_prefs(ctx, name)
  prefs.edit().remove(key).apply()
  @JniRuntime.check_jni()
}

///|
/// Edit `self` in a scoped batch: invokes `f(editor)` and calls `apply()`
/// (or `commit()` when `commit=true`) only if `f` returns without raising.
pub fn SharedPreferences::edit_with(
  self : SharedPreferences,
  commit~ : Bool = false,
  f : (SharedPreferences_Editor) -> Unit raise @JniRuntime.JniError,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let ed = self.edit()
  @JniRuntime.check_jni()
  f(ed)
  if commit {
    ignore(ed.commit())
  } else {
    ed.apply()
  }
  @JniRuntime.check_jni()
}
