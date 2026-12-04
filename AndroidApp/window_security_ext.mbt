///|
/// - **Overlay**: builder-values

///|
/// Enable or disable Android screen-capture / screenshot protection on
/// `self.window()` using
/// `@AndroidView.WindowManager_LayoutParams_FLAG_SECURE` (`0x2000`).
///
/// Returns `true` when the flag update succeeded on Android, or `false` safely
/// on non-Android hosts without a JVM (or if a JNI exception occurred).
pub fn Activity::set_screen_capture_protected(
  self : Activity,
  protect : Bool,
) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  let win = self.window()
  if protect {
    win.add_flags(@AndroidView.WindowManager_LayoutParams_FLAG_SECURE)
  } else {
    win.clear_flags(@AndroidView.WindowManager_LayoutParams_FLAG_SECURE)
  }
  @JniRuntime.check_jni() catch {
    _ => return false
  }
  true
}

///|
/// Enable or disable keeping the device screen awake while `self` is visible
/// using
/// `@AndroidView.WindowManager_LayoutParams_FLAG_KEEP_SCREEN_ON` (`0x80`).
///
/// Returns `true` when the flag update succeeded on Android, or `false` safely
/// on non-Android hosts without a JVM (or if a JNI exception occurred).
pub fn Activity::set_keep_screen_on(self : Activity, keep_on : Bool) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  let win = self.window()
  if keep_on {
    win.add_flags(@AndroidView.WindowManager_LayoutParams_FLAG_KEEP_SCREEN_ON)
  } else {
    win.clear_flags(@AndroidView.WindowManager_LayoutParams_FLAG_KEEP_SCREEN_ON)
  }
  @JniRuntime.check_jni() catch {
    _ => return false
  }
  true
}
