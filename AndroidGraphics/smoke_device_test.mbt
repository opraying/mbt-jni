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

///|
/// port-status: smoke
test "Canvas execute_batch renders commands in single JNI call" {
  if !@JniHarness.on_device() {
    return
  }
  let bmp = @AndroidGraphics.Bitmap::create_bitmap_int_int_config(
    8,
    8,
    @AndroidGraphics.Bitmap_Config::get_argb_8888(),
  )
  defer bmp.recycle()
  let canvas = @AndroidGraphics.Canvas::new_bitmap(bmp)
  let batch = @AndroidGraphics.DrawBatch::new()
  batch.save()
  batch.clip_rect(0.0, 0.0, 8.0, 8.0)
  // Fill entire 8x8 with opaque blue (0xFF0000FF), then top-left 2x2 with opaque red (0xFFFF0000)
  batch.fill_rect(0.0, 0.0, 8.0, 8.0, 0xFF0000FF)
  batch.fill_rect(0.0, 0.0, 2.0, 2.0, 0xFFFF0000)
  // Also exercise round rect, line, circle, clip_round_rect, text, and RGBA bitmap blit
  batch.stroke_rect(2.0, 2.0, 6.0, 6.0, 1.0, 0xFF00FF00)
  batch.fill_round_rect(3.0, 3.0, 7.0, 7.0, 1.0, 1.0, 0xFF00FF00)
  batch.draw_line(0.0, 7.0, 7.0, 7.0, 1.0, 0xFFFFFFFF)
  batch.draw_circle(6.0, 2.0, 1.0, 0xFFFFFF00)
  batch.clip_round_rect(0.0, 0.0, 8.0, 8.0, 1.0, 1.0)
  batch.draw_text("A", 1.0, 6.0, 6.0, 0xFFFFFFFF)
  assert_true(
    batch.draw_bitmap_rgba(
      b"\x11\x22\x33\xff",
      1,
      1,
      7.0,
      0.0,
      8.0,
      1.0,
    ),
  )
  batch.restore()

  let executed = canvas.execute_batch(batch)
  assert_eq(executed, batch.op_count())

  let pixels = bmp.to_rgba_bytes()
  assert_eq(pixels.length(), 8 * 8 * 4)
  // Pixel (0, 0) was filled red (R=0xFF, G=0x00, B=0x00, A=0xFF)
  assert_eq(pixels[0], b'\xff')
  assert_eq(pixels[1], b'\x00')
  assert_eq(pixels[2], b'\x00')
  assert_eq(pixels[3], b'\xff')
  // Pixel (7, 0) was blitted with RGBA (0x11, 0x22, 0x33, 0xFF)
  let p70 = 7 * 4
  assert_eq(pixels[p70], b'\x11')
  assert_eq(pixels[p70 + 1], b'\x22')
  assert_eq(pixels[p70 + 2], b'\x33')
  assert_eq(pixels[p70 + 3], b'\xff')

  // Also test direct buffer path directly
  let direct = match @JniRuntime.DirectBuffer::from_bytes(batch.to_bytes()) {
    Some(d) => d
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(canvas.execute_batch_buffer(direct, length=batch.byte_length()), batch.op_count())
}

///|
/// port-status: smoke
test "measure_text_batch computes single-line and wrapped metrics in one JNI call" {
  if !@JniHarness.on_device() {
    return
  }
  let metrics = @AndroidGraphics.measure_text_batch([
    @AndroidGraphics.TextMeasureRequest::new("", 16.0),
    @AndroidGraphics.TextMeasureRequest::new("Hello World", 20.0, bold=true),
    @AndroidGraphics.TextMeasureRequest::new(
      "One two three four five six seven eight",
      18.0,
      max_width=60.0,
      family=@AndroidGraphics.FONT_FAMILY_MONO,
    ),
  ])
  assert_eq(metrics.length(), 3)
  assert_eq(metrics[0].width, 0.0)
  assert_eq(metrics[0].line_count, 1)
  assert_true(metrics[1].width > 0.0)
  assert_true(metrics[1].height > 0.0)
  assert_true(metrics[1].ascent < 0.0)
  assert_true(metrics[1].descent > 0.0)
  assert_true(metrics[1].baseline > 0.0)
  assert_eq(metrics[1].line_count, 1)
  assert_true(metrics[2].line_count >= 2)
  assert_true(metrics[2].height > metrics[1].height)
}
