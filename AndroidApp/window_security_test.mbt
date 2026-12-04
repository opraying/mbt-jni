///|
test "Activity window security helpers return false safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  assert_eq(@AndroidView.WindowManager_LayoutParams_FLAG_SECURE, 0x2000)
  assert_eq(@AndroidView.WindowManager_LayoutParams_FLAG_KEEP_SCREEN_ON, 0x80)
  let activity = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  assert_true(!activity.set_screen_capture_protected(true))
  assert_true(!activity.set_screen_capture_protected(false))
  assert_true(!activity.set_keep_screen_on(true))
  assert_true(!activity.set_keep_screen_on(false))
}
