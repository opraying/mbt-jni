///|
test "Activity::has_permission returns false on host" {
  if @JniRuntime.is_android() {
    return
  }
  let act = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  assert_false(act.has_permission("android.permission.RECORD_AUDIO"))
}

///|
async test "Activity permission and result async helpers behave safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let act = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  let empty_res = act.request_permissions_async([][:])
  assert_eq(empty_res.length(), 0)

  let mut perm_unavail = false
  ignore(act.request_permission_async("android.permission.RECORD_AUDIO")) catch {
    @JniRuntime.JniError::Exception(_) as e => perm_unavail = e.is_unavailable()
    _ => ()
  }
  assert_true(perm_unavail)

  let mut result_unavail = false
  let dummy_intent = @AndroidContent.Intent::from_jobject(
    @JniRuntime.null_object(),
  )
  ignore(act.start_activity_for_result_async(dummy_intent)) catch {
    @JniRuntime.JniError::Exception(_) as e =>
      result_unavail = e.is_unavailable()
    _ => ()
  }
  assert_true(result_unavail)
}

///|
test "Activity callback permission and result helpers are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let act = @AndroidApp.Activity::from_jobject(@JniRuntime.null_object())
  let mut called = false
  let mut count = -1
  let sub1 = act.request_permissions_callback(
    ["android.permission.CAMERA"][:],
    fn(res) {
      called = true
      count = res.length()
    },
  )
  assert_true(called)
  assert_eq(count, 0)
  assert_false(sub1.is_active())
  sub1.cancel()

  let dummy_intent = @AndroidContent.Intent::from_jobject(
    @JniRuntime.null_object(),
  )
  let sub2 = act.start_activity_for_result_callback(dummy_intent, fn(_c, _d) {
    ()
  })
  assert_false(sub2.is_active())
  sub2.cancel()
}
