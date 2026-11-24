///|
test "AndroidxBrowserTrusted exposes TrustedWebActivityIntentBuilder and TrustedWebActivityIntent" {
  assert_eq(
    @AndroidxBrowserTrusted.TrustedWebActivityIntentBuilder::static_class_name(),
    Some(b"androidx/browser/trusted/TrustedWebActivityIntentBuilder"),
  )
  assert_eq(
    @AndroidxBrowserTrusted.TrustedWebActivityIntent::static_class_name(),
    Some(b"androidx/browser/trusted/TrustedWebActivityIntent"),
  )
}
