///|
/// - **Overlay**: builder-values

///|
/// Returns the default JVM locale as a BCP 47 language tag (e.g. `"en-US"`).
pub fn current_locale_tag() -> String raise @JniRuntime.JniError {
  let tag = Locale::get_default().to_language_tag()
  @JniRuntime.check_jni()
  tag
}
