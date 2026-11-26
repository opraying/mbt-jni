///|
test "JByteArray scalar FFI stubs and DirectBuffer BytesView bounds on host" {
  let obj = null_object()
  assert_eq(jni_byte_array_get_one(obj, 0), 0)
  jni_byte_array_set_one(obj, 0, 0xAB)

  let raw = b"\x10\x20\x30\x40\x50"
  let slice = raw[1:4]

  let dummy : DirectBuffer = { obj, addr: 0UL, cap: 4, }
  assert_true(!dummy.write_bytes_view(-1, slice))
  assert_true(!dummy.write_bytes_view(2, slice))
  assert_true(!dummy.write_bytes_view(5, raw[0:0]))
  // Valid bounds reach the C copy helper (returns false on host stub, true on Android).
  if !is_android() {
    assert_true(!dummy.write_bytes_view(1, slice))
  }

  let jba = JByteArray::from_jobject(obj)
  assert_eq(jba[:], b"")
  assert_eq(jba.clamped_view(start=-1, end=5), b"")
}
