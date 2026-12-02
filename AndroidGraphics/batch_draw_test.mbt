///|
test "DrawBatch encodes all opcodes in little-endian binary format" {
  let batch = @AndroidGraphics.DrawBatch::new(initial_capacity=16)
  assert_eq(batch.byte_length(), 0)
  assert_eq(batch.op_count(), 0)

  batch.save()
  batch.translate(1.0, 2.0)
  batch.scale(2.0, 0.5)
  batch.rotate(90.0, px=10.0, py=20.0)
  batch.clip_rect(0.0, 0.0, 100.0, 100.0)
  batch.clip_round_rect(2.0, 2.0, 98.0, 98.0, 8.0, 8.0)
  batch.fill_rect(4.0, 4.0, 40.0, 40.0, 0xFFFF0000)
  batch.clear_rect(4.0, 4.0, 12.0, 12.0)
  batch.stroke_rect(6.0, 6.0, 42.0, 42.0, 2.0, 0xFF00FF00)
  batch.fill_round_rect(10.0, 10.0, 50.0, 50.0, 4.0, 4.0, 0xFF0000FF)
  batch.stroke_round_rect(12.0, 12.0, 52.0, 52.0, 4.0, 4.0, 1.5, 0xFFFFFFFF)
  batch.draw_line(0.0, 0.0, 100.0, 100.0, 3.0, 0xFF112233)
  batch.draw_circle(50.0, 50.0, 16.0, 0xFF445566, stroke_width=2.0, stroke=true)
  batch.draw_text(
    "Hié",
    8.0,
    24.0,
    18.0,
    0xFF000000,
    font_flags=@AndroidGraphics.FONT_FLAG_BOLD,
  )
  assert_true(
    batch.draw_bitmap_rgba(
      b"\xff\x00\x00\xff\x00\xff\x00\xff",
      2,
      1,
      0.0,
      0.0,
      20.0,
      10.0,
      alpha=200,
    ),
  )
  // Invalid bitmap dimensions/length must be rejected without appending.
  let len_before_bad = batch.byte_length()
  let ops_before_bad = batch.op_count()
  assert_true(!batch.draw_bitmap_rgba(b"\xff\x00", 1, 1, 0.0, 0.0, 1.0, 1.0))
  assert_eq(batch.byte_length(), len_before_bad)
  assert_eq(batch.op_count(), ops_before_bad)
  batch.restore()

  assert_eq(batch.op_count(), 16)
  let bytes = batch.to_bytes()
  assert_eq(bytes.length(), batch.byte_length())
  // First op is SAVE (1), last op is RESTORE (2).
  assert_eq(bytes[0].to_int(), @AndroidGraphics.DRAW_OP_SAVE)
  assert_eq(bytes[1].to_int(), @AndroidGraphics.DRAW_OP_TRANSLATE)
  assert_eq(
    bytes[bytes.length() - 1].to_int(),
    @AndroidGraphics.DRAW_OP_RESTORE,
  )
  // 1.0f in IEEE-754 LE = 0x00, 0x00, 0x80, 0x3F
  assert_eq(bytes[2].to_int(), 0x00)
  assert_eq(bytes[3].to_int(), 0x00)
  assert_eq(bytes[4].to_int(), 0x80)
  assert_eq(bytes[5].to_int(), 0x3F)

  batch.clear()
  assert_eq(batch.byte_length(), 0)
  assert_eq(batch.op_count(), 0)

  batch.clear_rect(1.0, 2.0, 3.0, 4.0)
  assert_eq(batch.op_count(), 1)
  assert_eq(batch.byte_length(), 17)
  let cbytes = batch.to_bytes()
  assert_eq(cbytes[0].to_int(), @AndroidGraphics.DRAW_OP_CLEAR_RECT)
}

///|
test "encode_text_measure_batch and decode_text_metrics_batch round-trip" {
  let reqs = [
    @AndroidGraphics.TextMeasureRequest::new("Hello", 16.0, bold=true),
    @AndroidGraphics.TextMeasureRequest::new(
      "Wrap text",
      14.0,
      max_width=80.0,
      italic=true,
      family=@AndroidGraphics.FONT_FAMILY_MONO,
      include_pad=true,
    ),
  ]
  let encoded = @AndroidGraphics.encode_text_measure_batch(reqs)
  // Count (LE i32) == 2
  assert_eq(encoded[0].to_int(), 2)
  assert_eq(encoded[1].to_int(), 0)
  assert_eq(encoded[2].to_int(), 0)
  assert_eq(encoded[3].to_int(), 0)

  // Construct 1 synthetic 36-byte TextMetrics record (line_count = 3).
  let rec : Array[Byte] = Array::make(36, b'\x00')
  // width = 1.0f (0x3F800000)
  rec[2] = b'\x80'
  rec[3] = b'\x3f'
  // line_count at offset 32 = 3
  rec[32] = b'\x03'
  let decoded = match
    @AndroidGraphics.decode_text_metrics_batch(Bytes::from_array(rec[:]), 1) {
    Some(arr) => arr
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(decoded.length(), 1)
  assert_eq(decoded[0].width, 1.0)
  assert_eq(decoded[0].line_count, 3)
  assert_true(
    @AndroidGraphics.decode_text_metrics_batch(Bytes::from_array(rec[:]), 2)
    is None,
  )
  assert_true(@AndroidGraphics.decode_text_metrics_batch(b"", -1) is None)
}

///|
test "Canvas batch draw and measure_text_batch raise unavailable JniError on host" {
  if @JniRuntime.is_android() {
    return
  }
  let canvas = @AndroidGraphics.Canvas::from_jobject(@JniRuntime.null_object())
  let batch = @AndroidGraphics.DrawBatch::new()
  batch.fill_rect(0.0, 0.0, 10.0, 10.0, 0xFFFF0000)

  let mut bytes_unavail = false
  ignore(canvas.execute_batch_bytes(batch.to_bytes())) catch {
    e => bytes_unavail = e.is_unavailable()
  }
  assert_true(bytes_unavail)

  let mut batch_unavail = false
  ignore(canvas.execute_batch(batch)) catch {
    e => batch_unavail = e.is_unavailable()
  }
  assert_true(batch_unavail)

  let mut text_unavail = false
  ignore(
    @AndroidGraphics.measure_text_batch([
      @AndroidGraphics.TextMeasureRequest::new("hello", 16.0),
    ]),
  ) catch {
    e => text_unavail = e.is_unavailable()
  }
  assert_true(text_unavail)
}
