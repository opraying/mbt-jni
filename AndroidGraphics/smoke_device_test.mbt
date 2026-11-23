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

///|
/// port-status: smoke
test "Bitmap encoded bytes decode round trip" {
  if !@JniHarness.on_device() {
    return
  }
  assert_true(@AndroidGraphics.Bitmap::from_encoded_bytes(b"") is None)
  assert_true(
    @AndroidGraphics.Bitmap::from_encoded_bytes(b"not-an-image") is None,
  )
  let rgba = b"\xff\x00\x00\xff\x00\xff\x00\xff\x00\x00\xff\xff\x00\x00\x00\x00"
  let src = @AndroidGraphics.Bitmap::from_rgba_bytes(rgba, 2, 2)
  defer src.recycle()
  let baos = @JavaIo.ByteArrayOutputStream::new()
  assert_true(
    src.compress(
      @AndroidGraphics.Bitmap_CompressFormat::get_png(),
      100,
      baos,
    ),
  )
  let png_bytes = baos.to_byte_array().to_bytes()
  match @AndroidGraphics.Bitmap::from_encoded_bytes(png_bytes) {
    None => assert_true(false)
    Some(decoded) => {
      defer decoded.recycle()
      assert_eq(decoded.width(), 2)
      assert_eq(decoded.height(), 2)
      assert_eq(decoded.to_rgba_bytes(), rgba)
    }
  }
}
