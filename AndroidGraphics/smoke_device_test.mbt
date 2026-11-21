///|
/// port-status: accepted
test "point coordinates round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let point = @AndroidGraphics.Point::new_int_int(3, 4)
  assert_eq(point.get_x(), 3)
  assert_eq(point.get_y(), 4)
}
