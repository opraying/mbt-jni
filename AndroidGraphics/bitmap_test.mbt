///|
test "Bitmap RGBA helpers raise unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut from_unavail = false
  try {
    ignore(@AndroidGraphics.Bitmap::from_rgba_bytes(b"\x11\x22\x33\xff", 1, 1))
  } catch {
    e => from_unavail = e.is_unavailable()
  }
  assert_true(from_unavail)

  let mut to_unavail = false
  try {
    let bmp = @AndroidGraphics.Bitmap::from_jobject(@JniRuntime.null_object())
    ignore(bmp.to_rgba_bytes())
  } catch {
    e => to_unavail = e.is_unavailable()
  }
  assert_true(to_unavail)

  let mut encoded_unavail = false
  try {
    ignore(@AndroidGraphics.Bitmap::from_encoded_bytes(b"\x89PNG\r\n\x1a\n"))
  } catch {
    e => encoded_unavail = e.is_unavailable()
  }
  assert_true(encoded_unavail)

  let mut empty_unavail = false
  try {
    ignore(@AndroidGraphics.Bitmap::from_encoded_bytes(b""))
  } catch {
    e => empty_unavail = e.is_unavailable()
  }
  assert_true(empty_unavail)
}
