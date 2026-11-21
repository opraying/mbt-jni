///|
/// port-status: smoke
test "spannable string keeps its text" {
  if !@JniHarness.on_device() {
    return
  }
  let text = @AndroidText.SpannableString::new("hi")
  assert_eq(text.to_string_(), Some("hi"))
}
