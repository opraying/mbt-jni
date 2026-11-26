///|
/// - **Overlay**: builder-values

///|
/// Build a configured `CustomTabsIntent` with common UI options.
pub fn CustomTabsIntent::make(
  toolbar_color~ : Int32? = None,
  show_title~ : Bool = true,
  url_bar_hiding~ : Bool = false,
  share_state~ : Int32? = None,
) -> CustomTabsIntent raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let builder = CustomTabsIntent_Builder::new()
  match toolbar_color {
    Some(color) => ignore(builder.set_toolbar_color(color))
    None => ()
  }
  ignore(builder.set_show_title(show_title))
  ignore(builder.set_url_bar_hiding_enabled(url_bar_hiding))
  match share_state {
    Some(state) => ignore(builder.set_share_state(state))
    None => ()
  }
  let intent = builder.build()
  @JniRuntime.check_jni()
  intent
}

///|
/// Launch `url` in a Chrome Custom Tab from `context`.
pub fn[C : @AndroidContent.IsContext] CustomTabsIntent::open_url(
  self : CustomTabsIntent,
  context : C,
  url : String,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let uri = @AndroidNet.Uri::parse(url)
  self.launch_url(context, uri)
  @JniRuntime.check_jni()
}
