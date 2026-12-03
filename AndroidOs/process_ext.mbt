///|
/// - **Overlay**: builder-values

///|
/// Return Android's `Build.VERSION.SDK_INT`, or `0` safely on non-Android hosts.
pub fn sdk_int() -> Int32 {
  if !@JniRuntime.is_android() {
    return 0
  }
  Build_VERSION::get_sdk_int()
}

///|
/// Return `true` when running on Android API level `>= api_level`.
/// Returns `false` on non-Android hosts for any positive `api_level`.
pub fn is_sdk_at_least(api_level : Int32) -> Bool {
  sdk_int() >= api_level
}

///|
/// Return Android's `Build.MODEL`, or `""` safely on non-Android hosts.
pub fn device_model() -> String {
  if !@JniRuntime.is_android() {
    return ""
  }
  match Build::get_model() {
    Some(m) => m
    None => ""
  }
}

///|
/// Return Android's `Build.MANUFACTURER`, or `""` safely on non-Android hosts.
pub fn device_manufacturer() -> String {
  if !@JniRuntime.is_android() {
    return ""
  }
  match Build::get_manufacturer() {
    Some(m) => m
    None => ""
  }
}

///|
/// Return the current process ID (`Process.myPid()`), or `0` on non-Android hosts.
pub fn current_pid() -> Int32 {
  if !@JniRuntime.is_android() {
    return 0
  }
  Process::my_pid()
}

///|
/// Return the current thread ID (`Process.myTid()`), or `0` on non-Android hosts.
pub fn current_tid() -> Int32 {
  if !@JniRuntime.is_android() {
    return 0
  }
  Process::my_tid()
}

///|
/// Return the current UID (`Process.myUid()`), or `0` on non-Android hosts.
pub fn current_uid() -> Int32 {
  if !@JniRuntime.is_android() {
    return 0
  }
  Process::my_uid()
}

///|
/// Return milliseconds since boot excluding deep sleep (`SystemClock.uptimeMillis()`),
/// or `0L` safely on non-Android hosts.
pub fn uptime_millis() -> Int64 {
  if !@JniRuntime.is_android() {
    return 0L
  }
  SystemClock::uptime_millis()
}

///|
/// Return milliseconds since boot including deep sleep (`SystemClock.elapsedRealtime()`),
/// or `0L` safely on non-Android hosts.
pub fn elapsed_realtime_millis() -> Int64 {
  if !@JniRuntime.is_android() {
    return 0L
  }
  SystemClock::elapsed_realtime()
}

///|
/// Return `true` when external storage is mounted (`Environment.MEDIA_MOUNTED`),
/// or `false` safely on non-Android hosts.
pub fn is_external_storage_mounted() -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match Environment::external_storage_state() {
    Some(state) => state == Environment_MEDIA_MOUNTED
    None => false
  }
}
