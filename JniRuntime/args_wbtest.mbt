///|
#borrow(buf)
extern "C" fn jni_bytes_at(buf : Bytes, index : Int32) -> Int32 = "jni_bytes_at"

///|
test "bytes passed to c are nul terminated" {
  let raw = b"abc"
  assert_eq(jni_bytes_at(raw, raw.length()), 0)
  let empty = b""
  assert_eq(jni_bytes_at(empty, empty.length()), 0)
}
