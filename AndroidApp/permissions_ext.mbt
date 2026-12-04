///|
/// - **Overlay**: raii-async

///|
/// Return `true` when `self` currently holds Android runtime `permission`
/// (`PackageManager.PERMISSION_GRANTED`). Returns `false` on non-Android hosts.
pub fn Activity::has_permission(self : Activity, permission : String) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  self.check_self_permission(permission) ==
  @AndroidContentPm.PackageManager_PERMISSION_GRANTED
}

///|
/// Request one or more Android runtime permissions via `Activity.requestPermissions`
/// and suspend the current `@async` coroutine until `MbtActivity.onRequestPermissionsResult`
/// fires. Fast-paths immediately when every requested permission is already granted,
/// and cleans up its waiter via `defer` if the task is cancelled while the system
/// permission dialog is visible.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts when
/// `permissions` is non-empty.
pub async fn Activity::request_permissions_async(
  self : Activity,
  permissions : ArrayView[String],
) -> Map[String, Bool] {
  if permissions.length() == 0 {
    return Map([])
  }
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let mut all_granted = true
  for perm in permissions {
    if !self.has_permission(perm) {
      all_granted = false
      break
    }
  }
  if all_granted {
    let out : Map[String, Bool] = Map([])
    for perm in permissions {
      out[perm] = true
    }
    return out
  }
  let jstrings : Array[@JavaLang.JString?] = Array(
    capacity=permissions.length(),
  )
  for perm in permissions {
    match @JniRuntime.jstring(perm) {
      Some(obj) => jstrings.push(Some(@JavaLang.JString::from_jobject(obj)))
      None => raise @JniRuntime.Missing
    }
  }
  let jarr = match @JniRuntime.JObjectArray::from_array(jstrings[:]) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
  let box = @JniRuntime.CallBox::new()
  let result_ref : Ref[Map[String, Bool]] = { val: Map([]), }
  let req_code = @JniRuntime.alloc_permission_result_waiter(fn(
    perms_obj,
    grants_obj,
  ) {
    let perms_arr : @JniRuntime.JObjectArray[@JavaLang.JString] = @JniRuntime.JObjectArray::from_jobject(
      perms_obj,
    )
    let grants_arr = @JniRuntime.JIntArray::from_jobject(grants_obj)
    let n = perms_arr.length().min(grants_arr.length())
    let out : Map[String, Bool] = Map([])
    for i = 0; i < n; i = i + 1 {
      match perms_arr.get(i) {
        Some(js) => {
          let name = js.as_jobject().as_string()
          out[name] = grants_arr.get(i) ==
            @AndroidContentPm.PackageManager_PERMISSION_GRANTED
        }
        None => ()
      }
    }
    result_ref.val = out
    box.complete()
  })
  defer @JniRuntime.cancel_permission_result_waiter(req_code)
  if @JniRuntime.is_main_thread() {
    self.request_permissions(jarr, req_code)
  } else {
    @JniRuntime.dispatch_main(fn() { self.request_permissions(jarr, req_code) })
  }
  box.wait()
  result_ref.val
}

///|
/// Request a single Android runtime `permission` and suspend until the user
/// responds, returning `true` when granted.
pub async fn Activity::request_permission_async(
  self : Activity,
  permission : String,
) -> Bool {
  let res = self.request_permissions_async([permission][:])
  res.get(permission).unwrap_or(false)
}

///|
/// Launch `intent` via `Activity.startActivityForResult` and suspend the current
/// `@async` coroutine until `MbtActivity.onActivityResult` delivers `(result_code, data)`.
/// Cleans up its waiter via `defer` if the task is cancelled before the activity returns.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts.
pub async fn[T : @AndroidContent.IsIntent] Activity::start_activity_for_result_async(
  self : Activity,
  intent : T,
) -> (Int32, @AndroidContent.Intent?) {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let target_intent = intent.as_intent()
  let box = @JniRuntime.CallBox::new()
  let out_ref : Ref[(Int32, @AndroidContent.Intent?)] = { val: (0, None), }
  let req_code = @JniRuntime.alloc_activity_result_waiter(fn(res_code, data) {
    out_ref.val = (res_code, data.map(@AndroidContent.Intent::from_jobject))
    box.complete()
  })
  defer @JniRuntime.cancel_activity_result_waiter(req_code)
  if @JniRuntime.is_main_thread() {
    self.start_activity_for_result(target_intent, req_code)
  } else {
    @JniRuntime.dispatch_main(fn() {
      self.start_activity_for_result(target_intent, req_code)
    })
  }
  box.wait()
  out_ref.val
}

///|
/// Non-coroutine callback companion to `Activity::request_permissions_async`.
/// Invokes `on_result` with a `Map[String, Bool]` when the system permission
/// dialog finishes (or immediately if all requested permissions are already
/// granted). Returns a `Subscription` whose `cancel()` detaches the waiter.
/// Calls `on_result(Map([]))` and returns `Subscription::empty()` safely on host.
pub fn Activity::request_permissions_callback(
  self : Activity,
  permissions : ArrayView[String],
  on_result : (Map[String, Bool]) -> Unit,
) -> @JniRuntime.Subscription {
  if permissions.length() == 0 || !@JniRuntime.is_android() {
    on_result(Map([]))
    return @JniRuntime.Subscription::empty()
  }
  let mut all_granted = true
  for perm in permissions {
    if !self.has_permission(perm) {
      all_granted = false
      break
    }
  }
  if all_granted {
    let out : Map[String, Bool] = Map([])
    for perm in permissions {
      out[perm] = true
    }
    on_result(out)
    return @JniRuntime.Subscription::empty()
  }
  let jstrings : Array[@JavaLang.JString?] = Array(
    capacity=permissions.length(),
  )
  for perm in permissions {
    match @JniRuntime.jstring(perm) {
      Some(obj) => jstrings.push(Some(@JavaLang.JString::from_jobject(obj)))
      None => {
        on_result(Map([]))
        return @JniRuntime.Subscription::empty()
      }
    }
  }
  let jarr = match @JniRuntime.JObjectArray::from_array(jstrings[:]) {
    Some(arr) => arr
    None => {
      on_result(Map([]))
      return @JniRuntime.Subscription::empty()
    }
  }
  let req_code = @JniRuntime.alloc_permission_result_waiter(fn(
    perms_obj,
    grants_obj,
  ) {
    let perms_arr : @JniRuntime.JObjectArray[@JavaLang.JString] = @JniRuntime.JObjectArray::from_jobject(
      perms_obj,
    )
    let grants_arr = @JniRuntime.JIntArray::from_jobject(grants_obj)
    let n = perms_arr.length().min(grants_arr.length())
    let out : Map[String, Bool] = Map([])
    for i = 0; i < n; i = i + 1 {
      match perms_arr.get(i) {
        Some(js) => {
          let name = js.as_jobject().as_string()
          out[name] = grants_arr.get(i) ==
            @AndroidContentPm.PackageManager_PERMISSION_GRANTED
        }
        None => ()
      }
    }
    on_result(out)
  })
  if @JniRuntime.is_main_thread() {
    self.request_permissions(jarr, req_code)
  } else {
    @JniRuntime.dispatch_main(fn() { self.request_permissions(jarr, req_code) })
  }
  @JniRuntime.Subscription::new(fn() {
    @JniRuntime.cancel_permission_result_waiter(req_code)
  })
}

///|
/// Non-coroutine callback companion to `Activity::start_activity_for_result_async`.
/// Launches `intent` via `startActivityForResult` and invokes `on_result` with
/// `(result_code, data_intent)` when the target activity finishes.
/// Returns `Subscription::empty()` safely on non-Android hosts without invoking
/// `on_result`.
pub fn[T : @AndroidContent.IsIntent] Activity::start_activity_for_result_callback(
  self : Activity,
  intent : T,
  on_result : (Int32, @AndroidContent.Intent?) -> Unit,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  let target_intent = intent.as_intent()
  let req_code = @JniRuntime.alloc_activity_result_waiter(fn(res_code, data) {
    on_result(res_code, data.map(@AndroidContent.Intent::from_jobject))
  })
  if @JniRuntime.is_main_thread() {
    self.start_activity_for_result(target_intent, req_code)
  } else {
    @JniRuntime.dispatch_main(fn() {
      self.start_activity_for_result(target_intent, req_code)
    })
  }
  @JniRuntime.Subscription::new(fn() {
    @JniRuntime.cancel_activity_result_waiter(req_code)
  })
}
