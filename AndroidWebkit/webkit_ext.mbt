///|
/// - **Overlay**: higher-order
///
/// Ergonomic, host-safe helpers over `WebView`, `WebSettings`, and `CookieManager`.

///|
/// Enable or disable JavaScript execution, DOM storage, and database storage
/// on `WebSettings`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebSettings::enable_js_and_dom(
  self : WebSettings,
  enabled~ : Bool = true,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.set_java_script_enabled(enabled)
  self.set_dom_storage_enabled(enabled)
  self.set_database_enabled(enabled)
  @JniRuntime.check_jni()
}

///|
/// Configure common embedded-app defaults on `WebSettings`: viewport scaling,
/// JavaScript/DOM toggles, restricted file/content access, disabled built-in
/// zoom chrome, and mixed-content policy.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebSettings::configure_app_defaults(
  self : WebSettings,
  javascript~ : Bool = true,
  dom_storage~ : Bool = true,
  media_playback_requires_user_gesture~ : Bool = true,
  allow_file_access~ : Bool = false,
  allow_content_access~ : Bool = false,
  mixed_content_mode~ : Int32 = WebSettings_MIXED_CONTENT_NEVER_ALLOW,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.set_java_script_enabled(javascript)
  self.set_dom_storage_enabled(dom_storage)
  self.set_use_wide_view_port(true)
  self.set_load_with_overview_mode(true)
  self.set_media_playback_requires_user_gesture(
    media_playback_requires_user_gesture,
  )
  self.set_allow_file_access(allow_file_access)
  self.set_allow_content_access(allow_content_access)
  self.set_mixed_content_mode(mixed_content_mode)
  self.set_built_in_zoom_controls(false)
  self.set_display_zoom_controls(false)
  @JniRuntime.check_jni()
}

///|
/// Set a custom User-Agent string on `WebSettings` (or pass `None` to restore
/// the WebView system default).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebSettings::set_user_agent(
  self : WebSettings,
  user_agent : String?,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.set_user_agent_string(user_agent)
  @JniRuntime.check_jni()
}

///|
/// Read the active User-Agent string from `WebSettings`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebSettings::user_agent(
  self : WebSettings,
) -> String? raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let ua = self.user_agent_string()
  @JniRuntime.check_jni()
  ua
}

///|
/// Fetch `self.settings()`, apply `WebSettings::configure_app_defaults`, and
/// return the `WebSettings` handle for any additional tweaks.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::configure_app_defaults(
  self : WebView,
  javascript~ : Bool = true,
  dom_storage~ : Bool = true,
  media_playback_requires_user_gesture~ : Bool = true,
  allow_file_access~ : Bool = false,
  allow_content_access~ : Bool = false,
  mixed_content_mode~ : Int32 = WebSettings_MIXED_CONTENT_NEVER_ALLOW,
) -> WebSettings raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let settings = self.settings()
  settings.configure_app_defaults(
    javascript~,
    dom_storage~,
    media_playback_requires_user_gesture~,
    allow_file_access~,
    allow_content_access~,
    mixed_content_mode~,
  )
  settings
}

///|
/// Load UTF-8 HTML content into `WebView` with an optional `base_url` and
/// `history_url` (`WebView::load_data_with_base_url`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::load_html_utf8(
  self : WebView,
  html : String,
  base_url~ : String? = None,
  history_url~ : String? = None,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.load_data_with_base_url(
    base_url,
    html,
    Some("text/html"),
    Some("utf-8"),
    history_url,
  )
  @JniRuntime.check_jni()
}

///|
/// Load `url` with extra HTTP request `headers` (`(name, value)` pairs).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::load_url_with_headers(
  self : WebView,
  url : String,
  headers : ArrayView[(String, String)],
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if headers.is_empty() {
    self.load_url(url)
    @JniRuntime.check_jni()
    return
  }
  let map : @JavaUtil.HashMap[@JavaLang.JString, @JavaLang.JString] = @JavaUtil.HashMap::new()
  for pair in headers {
    let k_obj = match @JniRuntime.jstring(pair.0) {
      Some(o) => @JavaLang.JString::from_jobject(o)
      None => raise @JniRuntime.Missing
    }
    let v_obj = match @JniRuntime.jstring(pair.1) {
      Some(o) => @JavaLang.JString::from_jobject(o)
      None => raise @JniRuntime.Missing
    }
    ignore(map.put(k_obj, v_obj))
  }
  self.load_url_map(url, map)
  @JniRuntime.check_jni()
}

///|
/// Asynchronously evaluate `script` in the current page context, optionally
/// delivering the JSON-encoded result string to `on_result`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::eval_js(
  self : WebView,
  script : String,
  on_result~ : ((String?) -> Unit)? = None,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  match on_result {
    Some(cb) => {
      let vc = ValueCallback::implement(fn(val : @JavaLang.JString?) {
        cb(val.map(fn(s) { s.to_string_() }))
      })
      self.evaluate_javascript(script, Some(vc))
    }
    None =>
      self.evaluate_javascript(
        script,
        (None : ValueCallback[@JavaLang.JString]?),
      )
  }
  @JniRuntime.check_jni()
}

///|
/// Return `true` if `WebView` has back navigation history, checking JNI errors.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::can_go_back_safe(
  self : WebView,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let ok = self.can_go_back()
  @JniRuntime.check_jni()
  ok
}

///|
/// Return `true` if `WebView` has forward navigation history, checking JNI errors.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::can_go_forward_safe(
  self : WebView,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let ok = self.can_go_forward()
  @JniRuntime.check_jni()
  ok
}

///|
/// Navigate back one page when `can_go_back()` is `true`, returning whether
/// navigation occurred.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::go_back_if_possible(
  self : WebView,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let can = self.can_go_back()
  if can {
    self.go_back()
  }
  @JniRuntime.check_jni()
  can
}

///|
/// Navigate forward one page when `can_go_forward()` is `true`, returning
/// whether navigation occurred.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::go_forward_if_possible(
  self : WebView,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let can = self.can_go_forward()
  if can {
    self.go_forward()
  }
  @JniRuntime.check_jni()
  can
}

///|
/// Clear `WebView` cache (and optionally navigation history and form data).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::clear_web_cache(
  self : WebView,
  include_disk_files~ : Bool = true,
  clear_history~ : Bool = false,
  clear_form_data~ : Bool = false,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.clear_cache(include_disk_files)
  if clear_history {
    self.clear_history()
  }
  if clear_form_data {
    self.clear_form_data()
  }
  @JniRuntime.check_jni()
}

///|
/// Pause `WebView` rendering/media (`on_pause`) and timers (`pause_timers`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::pause_all(self : WebView) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.on_pause()
  self.pause_timers()
  @JniRuntime.check_jni()
}

///|
/// Resume `WebView` rendering/media (`on_resume`) and timers (`resume_timers`).
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn WebView::resume_all(self : WebView) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  self.on_resume()
  self.resume_timers()
  @JniRuntime.check_jni()
}

///|
/// Enable cookies on the shared `CookieManager`, set `cookie` for `url`, and
/// optionally `flush()` to persistent storage.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn set_cookie_string(
  url : String,
  cookie : String,
  flush~ : Bool = true,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let manager = match CookieManager::instance() {
    Some(cm) => cm
    None => raise @JniRuntime.Missing
  }
  manager.set_accept_cookie(true)
  manager.set_cookie(url, cookie)
  if flush {
    manager.flush()
  }
  @JniRuntime.check_jni()
}

///|
/// Read the `Cookie` header string for `url` from the shared `CookieManager`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn get_cookie_string(url : String) -> String? raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let manager = match CookieManager::instance() {
    Some(cm) => cm
    None => raise @JniRuntime.Missing
  }
  let value = manager.get_cookie(url)
  @JniRuntime.check_jni()
  value
}

///|
/// Remove all cookies (or only session cookies when `session_only=true`) from
/// the shared `CookieManager`, optionally flushing to persistent storage.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn clear_cookies(
  session_only~ : Bool = false,
  flush~ : Bool = true,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let manager = match CookieManager::instance() {
    Some(cm) => cm
    None => raise @JniRuntime.Missing
  }
  let cb : ValueCallback[@JavaLang.Boolean]? = None
  if session_only {
    manager.remove_session_cookies(cb)
  } else {
    manager.remove_all_cookies(cb)
  }
  if flush {
    manager.flush()
  }
  @JniRuntime.check_jni()
}
