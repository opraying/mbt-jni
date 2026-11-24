///|
/// port-status: smoke
test "WorkerPool processes DirectBuffers off-GIL under CheckJNI" {
  if !@JniHarness.on_device() {
    return
  }
  let pool = @JniRuntime.WorkerPool::new(worker_count=4)
  defer pool.close()
  let n = 32768
  let src_bytes = Bytes::from_iter(
    FixedArray::makei(n, fn(i) {
      match i % 4 {
        0 => b'\x10'
        1 => b'\x20'
        2 => b'\x30'
        _ => b'\xff'
      }
    }).iter(),
  )
  let src = match @JniRuntime.DirectBuffer::from_bytes(src_bytes) {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  let dst = match @JniRuntime.DirectBuffer::alloc(n) {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(
    pool.parallel_for_direct_buffer(
      src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_TO_BGRA,
      min_chunk_bytes=4096,
    ),
    n,
  )
  let out = match dst.to_bytes() {
    Some(b) => b
    None => {
      assert_true(false)
      return
    }
  }
  assert_eq(out[0], b'\x30')
  assert_eq(out[1], b'\x20')
  assert_eq(out[2], b'\x10')
  assert_eq(out[3], b'\xff')
  assert_eq(out[n - 4], b'\x30')
  assert_eq(out[n - 1], b'\xff')
}
