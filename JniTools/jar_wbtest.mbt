///|
fn put_u16_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
}

///|
fn put_u32_le(buf : FixedArray[Byte], off : Int32, v : Int32) -> Unit {
  buf[off] = (v & 0xFF).to_byte()
  buf[off + 1] = ((v >> 8) & 0xFF).to_byte()
  buf[off + 2] = ((v >> 16) & 0xFF).to_byte()
  buf[off + 3] = ((v >> 24) & 0xFF).to_byte()
}

///|
test "jar.c parse_cd truncated or corrupt second entry frees first entry cleanly" {
  // Construct a synthetic ZIP buffer with EOCD claiming 2 CD entries:
  // entry 0 is valid (46-byte header + 4-byte name "a.cl"),
  // entry 1 has corrupt central directory signature -> parse_cd fails at i=1.
  // Previously jar->count remained 0 so entry 0's name leaked on jni_jar_close.
  let cd0_len = 50 // 46 + 4 ("a.cl")
  let cd1_len = 46 // corrupt signature
  let eocd_off = cd0_len + cd1_len
  let total = eocd_off + 22
  let buf : FixedArray[Byte] = FixedArray::make(total, b'\x00')
  // Entry 0: valid CD header (0x02014b50) with name_len = 4
  put_u32_le(buf, 0, 0x02014b50)
  put_u16_le(buf, 28, 4)
  buf[46] = b'a'
  buf[47] = b'.'
  buf[48] = b'c'
  buf[49] = b'l'
  // Entry 1: invalid signature (0xDEADBEEF)
  put_u32_le(buf, cd0_len, 0x00001234)
  // EOCD (0x06054b50): count=2, cd_size=cd0_len+cd1_len, cd_off=0
  put_u32_le(buf, eocd_off, 0x06054b50)
  put_u16_le(buf, eocd_off + 10, 2)
  put_u32_le(buf, eocd_off + 12, cd0_len + cd1_len)
  put_u32_le(buf, eocd_off + 16, 0)

  let raw = jni_jar_open_bytes(Bytes::from_array(buf))
  assert_eq(raw, 0L)

  // Also test truncated entry 1 (<46 bytes remaining).
  let trunc_eocd_off = cd0_len + 10
  let trunc : FixedArray[Byte] = FixedArray::make(trunc_eocd_off + 22, b'\x00')
  put_u32_le(trunc, 0, 0x02014b50)
  put_u16_le(trunc, 28, 4)
  trunc[46] = b'b'
  trunc[47] = b'.'
  trunc[48] = b'c'
  trunc[49] = b'l'
  put_u32_le(trunc, trunc_eocd_off, 0x06054b50)
  put_u16_le(trunc, trunc_eocd_off + 10, 2)
  put_u32_le(trunc, trunc_eocd_off + 12, cd0_len + 10)
  put_u32_le(trunc, trunc_eocd_off + 16, 0)
  assert_eq(jni_jar_open_bytes(Bytes::from_array(trunc)), 0L)
}

///|
test "jar.c empty directory sources_fp and list_hand_mbt avoid qsort NULL UB" {
  // Non-existent dir has 0 files (previously called qsort(NULL, 0, ...)).
  let missing = "_build/nonexistent-jar-wbtest-dir-000"
  let fp_missing = jni_sources_fp(missing)
  assert_eq(fp_missing.length(), 16)
  assert_eq(jni_list_hand_mbt(missing), "")

  // Existing empty directory.
  let empty_dir = "_build/empty-jar-wbtest-dir"
  ignore(jni_mkdir("_build"))
  ignore(jni_mkdir(empty_dir))
  let fp_empty = jni_sources_fp(empty_dir)
  assert_eq(fp_empty.length(), 16)
  assert_eq(jni_list_hand_mbt(empty_dir), "")
}
