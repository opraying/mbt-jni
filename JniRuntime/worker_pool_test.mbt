///|
test "WorkerPool parallel_for_bytes executes all byte and pixel ops off-GIL" {
  assert_true(@JniRuntime.hardware_concurrency() >= 1)
  let pool = @JniRuntime.WorkerPool::new(worker_count=4)
  defer pool.close()
  assert_eq(pool.worker_count(), 4)
  assert_true(!pool.is_closed())

  let n = 65536
  let src_arr : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  for i = 0; i < n; i = i + 1 {
    src_arr[i] = (i % 251).to_byte()
  }
  let src = Bytes::from_iter(src_arr.iter())
  let dst : FixedArray[Byte] = FixedArray::make(n, b'\x00')

  // COPY
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      @JniRuntime.BYTE_OP_COPY,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0], src[0])
  assert_eq(dst[n - 1], src[n - 1])
  assert_true(pool.last_workers_used() >= 1)
  assert_eq(pool.jobs_completed(), 1L)

  // XOR
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      @JniRuntime.BYTE_OP_XOR,
      param0=0x5A,
      min_chunk_bytes=4096,
    ),
    n,
  )
  for i = 0; i < 64; i = i + 1 {
    assert_eq(dst[i], (src[i].to_int() ^ 0x5A).to_byte())
  }
  assert_eq(dst[n - 1], (src[n - 1].to_int() ^ 0x5A).to_byte())

  // ADD_CLAMP (+100 and -100)
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      @JniRuntime.BYTE_OP_ADD_CLAMP,
      param0=100,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0].to_int(), 100)
  assert_eq(dst[200].to_int(), 255)
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      @JniRuntime.BYTE_OP_ADD_CLAMP,
      param0=-100,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[50].to_int(), 0)
  assert_eq(dst[200].to_int(), 100)

  // INVERT
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      @JniRuntime.BYTE_OP_INVERT,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0].to_int(), 255)
  assert_eq(dst[10].to_int(), 245)

  // RGBA -> BGRA + premultiply + unpremultiply + luma + alpha scale
  let px_src = Bytes::from_iter(
    FixedArray::makei(n, fn(i) {
      match i % 4 {
        0 => b'\xc8' // R = 200
        1 => b'\x64' // G = 100
        2 => b'\x32' // B = 50
        _ => b'\x80' // A = 128
      }
    }).iter(),
  )
  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_TO_BGRA,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0], b'\x32')
  assert_eq(dst[1], b'\x64')
  assert_eq(dst[2], b'\xc8')
  assert_eq(dst[3], b'\x80')

  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_PREMULTIPLY,
      min_chunk_bytes=4096,
    ),
    n,
  )
  // (200 * 128 + 127) / 255 = 100, (100 * 128 + 127) / 255 = 50, (50 * 128 + 127) / 255 = 25
  assert_eq(dst[0].to_int(), 100)
  assert_eq(dst[1].to_int(), 50)
  assert_eq(dst[2].to_int(), 25)
  assert_eq(dst[3].to_int(), 128)

  // In-place unpremultiply back
  assert_eq(
    pool.parallel_for_bytes_mut(
      dst,
      @JniRuntime.BYTE_OP_RGBA_UNPREMULTIPLY,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0].to_int(), 199)
  assert_eq(dst[1].to_int(), 100)
  assert_eq(dst[2].to_int(), 50)
  assert_eq(dst[3].to_int(), 128)

  // LUMA_GRAY
  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_LUMA_GRAY,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0], dst[1])
  assert_eq(dst[1], dst[2])
  assert_eq(dst[3], b'\x80')

  // ALPHA_SCALE (scale = 128 -> 128 * 128 / 255 ~ 64)
  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_ALPHA_SCALE,
      param0=128,
      min_chunk_bytes=4096,
    ),
    n,
  )
  assert_eq(dst[0].to_int(), 200)
  assert_eq(dst[3].to_int(), 64)

  // FILL in-place sub-slice
  assert_eq(
    pool.parallel_for_bytes_mut(
      dst,
      @JniRuntime.BYTE_OP_FILL,
      param0=0x77,
      byte_offset=16,
      byte_len=32,
    ),
    32,
  )
  assert_eq(dst[15].to_int(), 64)
  assert_eq(dst[16].to_int(), 0x77)
  assert_eq(dst[47].to_int(), 0x77)
  assert_eq(dst[48].to_int(), 200)

  // Invalid bounds / non-multiple-of-4 pixel op
  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_RGBA_TO_BGRA,
      byte_len=3,
    ),
    -1,
  )
  assert_eq(
    pool.parallel_for_bytes(
      px_src,
      dst,
      @JniRuntime.BYTE_OP_COPY,
      byte_offset=-1,
    ),
    -1,
  )
}

///|
test "WorkerPool parallel_f32_transform and deterministic checksum" {
  let pool1 = @JniRuntime.WorkerPool::new(worker_count=1)
  let pool4 = @JniRuntime.WorkerPool::new(worker_count=4)
  defer pool1.close()
  defer pool4.close()

  let n = 16384
  let src : FixedArray[Float] = FixedArray::makei(n, fn(i) {
    Float::from_int(i - 8192) * 0.01
  })
  let dst : FixedArray[Float] = FixedArray::make(n, 0.0)

  assert_eq(
    pool4.parallel_f32_transform(
      src,
      dst,
      @JniRuntime.F32_OP_SCALE_BIAS,
      scale=2.0,
      bias=1.0,
      min_chunk=1024,
    ),
    n,
  )
  assert_true((dst[8192] - 1.0).abs() < 0.0001)
  assert_true((dst[8292] - 3.0).abs() < 0.001)

  assert_eq(
    pool4.parallel_f32_transform(
      src,
      dst,
      @JniRuntime.F32_OP_CLAMP,
      scale=-1.0,
      bias=1.0,
      min_chunk=1024,
    ),
    n,
  )
  assert_eq(dst[0], -1.0)
  assert_eq(dst[n - 1], 1.0)

  assert_eq(
    pool4.parallel_f32_transform(
      src,
      dst,
      @JniRuntime.F32_OP_ABS,
      min_chunk=1024,
    ),
    n,
  )
  assert_true(dst[0] > 80.0)
  assert_eq(dst[8192], 0.0)

  assert_eq(
    pool4.parallel_f32_transform(
      src,
      dst,
      @JniRuntime.F32_OP_SOFT_CLIP_TANH,
      scale=1.0,
      bias=0.0,
      min_chunk=1024,
    ),
    n,
  )
  assert_eq(dst[0], -1.0)
  assert_eq(dst[8192], 0.0)
  assert_eq(dst[n - 1], 1.0)

  // MIX_ADD: dst += src * 0.5
  let mix_dst : FixedArray[Float] = FixedArray::make(n, 10.0)
  assert_eq(
    @JniRuntime.parallel_f32_transform(
      src,
      mix_dst,
      @JniRuntime.F32_OP_MIX_ADD,
      scale=0.5,
      min_chunk=1024,
    ),
    n,
  )
  assert_true((mix_dst[8192] - 10.0).abs() < 0.0001)
  assert_true((mix_dst[8392] - 11.0).abs() < 0.001)

  // Checksum determinism across 1 worker, 4 workers, and default pool
  let data = Bytes::from_iter(
    FixedArray::makei(65536, fn(i) { (i * 17 + 3).to_byte() }).iter(),
  )
  let c1 = pool1.parallel_bytes_checksum(data, min_chunk_bytes=4096)
  let c4 = pool4.parallel_bytes_checksum(data, min_chunk_bytes=4096)
  let cdef = @JniRuntime.parallel_bytes_checksum(data, min_chunk_bytes=4096)
  assert_eq(c1, c4)
  assert_eq(c1, cdef)

  // Top-level byte helpers + close idempotence
  let tmp : FixedArray[Byte] = FixedArray::make(128, b'\x00')
  assert_eq(
    @JniRuntime.parallel_for_bytes(
      data,
      tmp,
      @JniRuntime.BYTE_OP_INVERT,
      byte_len=128,
    ),
    128,
  )
  assert_eq(
    @JniRuntime.parallel_for_bytes_mut(
      tmp,
      @JniRuntime.BYTE_OP_INVERT,
      byte_len=128,
    ),
    128,
  )
  assert_eq(tmp[0], data[0])
  assert_eq(tmp[127], data[127])

  pool4.close()
  pool4.close()
  assert_true(pool4.is_closed())
  assert_eq(pool4.worker_count(), 0)
  assert_eq(
    pool4.parallel_for_bytes(data, tmp, @JniRuntime.BYTE_OP_COPY, byte_len=16),
    -1,
  )
}
