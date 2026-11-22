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

///|
/// port-status: smoke
test "Bitmap RGBA bytes round trip" {
  if !@JniHarness.on_device() {
    return
  }
  let rgba = b"\xff\x00\x00\xff\x00\xff\x00\xff\x00\x00\xff\xff\x00\x00\x00\x00"
  let bmp = @AndroidGraphics.Bitmap::from_rgba_bytes(rgba, 2, 2)
  defer bmp.recycle()
  assert_eq(bmp.width(), 2)
  assert_eq(bmp.height(), 2)
  let out = bmp.to_rgba_bytes()
  assert_eq(out, rgba)
}
