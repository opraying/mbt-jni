///|
test "SAF range and mime helpers clamp bounds accurately" {
  assert_true(is_dir_mime_type("vnd.android.document/directory"))
  assert_true(!is_dir_mime_type("text/plain"))
  assert_true(!is_dir_mime_type(""))

  assert_eq(clamp_read_limit(100, 0L), 0)
  assert_eq(clamp_read_limit(100, -1L), 0)
  assert_eq(clamp_read_limit(0, 100L), 0)
  assert_eq(clamp_read_limit(100, 40L), 40)
  assert_eq(clamp_read_limit(100, 5000000000L), 100)

  assert_eq(discard_chunk_cap(0L), 0)
  assert_eq(discard_chunk_cap(-5L), 0)
  assert_eq(discard_chunk_cap(123L), 123)
  assert_eq(discard_chunk_cap(8192L), 8192)
  assert_eq(discard_chunk_cap(1000000L), 8192)

  assert_eq(range_out_capacity(0), 0)
  assert_eq(range_out_capacity(-10), 0)
  assert_eq(range_out_capacity(512), 512)
  assert_eq(range_out_capacity(65536), 65536)
  assert_eq(range_out_capacity(262144), 65536)
}
