///|
/// port-status: smoke
test "color drawable stores a color" {
  if !@JniHarness.on_device() {
    return
  }
  let drawable = @AndroidGraphicsDrawable.ColorDrawable::new_int(0xFF000000)
  assert_eq(drawable.get_color(), 0xFF000000)
}
