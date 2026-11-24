///|
pub const BYTE_OP_COPY : Int = 0

///|
pub const BYTE_OP_XOR : Int = 1

///|
pub const BYTE_OP_ADD_CLAMP : Int = 2

///|
pub const BYTE_OP_INVERT : Int = 3

///|
pub const BYTE_OP_RGBA_TO_BGRA : Int = 4

///|
pub const BYTE_OP_RGBA_PREMULTIPLY : Int = 5

///|
pub const BYTE_OP_RGBA_UNPREMULTIPLY : Int = 6

///|
pub const BYTE_OP_RGBA_LUMA_GRAY : Int = 7

///|
pub const BYTE_OP_RGBA_ALPHA_SCALE : Int = 8

///|
pub const BYTE_OP_FILL : Int = 9

///|
pub const F32_OP_SCALE_BIAS : Int = 0

///|
pub const F32_OP_CLAMP : Int = 1

///|
pub const F32_OP_ABS : Int = 2

///|
pub const F32_OP_SOFT_CLIP_TANH : Int = 3

///|
pub const F32_OP_MIX_ADD : Int = 4

///|
extern "C" fn jni_pool_hardware_concurrency() -> Int = "jni_pool_hardware_concurrency"

///|
extern "C" fn jni_pool_create(worker_count : Int) -> UInt64 = "jni_pool_create"

///|
extern "C" fn jni_pool_destroy(handle : UInt64) -> Unit = "jni_pool_destroy"

///|
extern "C" fn jni_pool_worker_count(handle : UInt64) -> Int = "jni_pool_worker_count"

///|
extern "C" fn jni_pool_jobs_completed(handle : UInt64) -> Int64 = "jni_pool_jobs_completed"

///|
extern "C" fn jni_pool_last_workers_used(handle : UInt64) -> Int = "jni_pool_last_workers_used"

///|
#borrow(src, dst)
extern "C" fn jni_pool_parallel_for_bytes(
  handle : UInt64,
  src : Bytes,
  dst : FixedArray[Byte],
  op : Int,
  param0 : Int,
  byte_offset : Int,
  byte_len : Int,
  min_chunk_bytes : Int,
) -> Int = "jni_pool_parallel_for_bytes"

///|
#borrow(buf)
extern "C" fn jni_pool_parallel_for_bytes_mut(
  handle : UInt64,
  buf : FixedArray[Byte],
  op : Int,
  param0 : Int,
  byte_offset : Int,
  byte_len : Int,
  min_chunk_bytes : Int,
) -> Int = "jni_pool_parallel_for_bytes_mut"

///|
extern "C" fn jni_pool_parallel_for_raw_addr(
  handle : UInt64,
  src_addr : UInt64,
  dst_addr : UInt64,
  op : Int,
  param0 : Int,
  byte_len : Int,
  min_chunk_bytes : Int,
) -> Int = "jni_pool_parallel_for_raw_addr"

///|
#borrow(src, dst)
extern "C" fn jni_pool_parallel_f32_transform(
  handle : UInt64,
  src : FixedArray[Float],
  dst : FixedArray[Float],
  op : Int,
  scale : Float,
  bias : Float,
  offset : Int,
  len : Int,
  min_chunk : Int,
) -> Int = "jni_pool_parallel_f32_transform"

///|
#borrow(data)
extern "C" fn jni_pool_parallel_bytes_checksum(
  handle : UInt64,
  data : Bytes,
  byte_offset : Int,
  byte_len : Int,
  min_chunk_bytes : Int,
) -> UInt = "jni_pool_parallel_bytes_checksum"

///|
/// Online CPU core count reported by `sysconf(_SC_NPROCESSORS_ONLN)`.
pub fn hardware_concurrency() -> Int {
  jni_pool_hardware_concurrency()
}

///|
/// Native C pthread worker pool executing bulk byte, pixel, `DirectBuffer`, and
/// float32 transforms off the MoonBit GIL under `JNI_GIL_RELEASE_SCOPE`.
pub struct WorkerPool {
  priv mut handle : UInt64
  priv mut closed : Bool
}

///|
/// Creates a worker pool with `worker_count` workers (`<= 0` auto-detects).
pub fn WorkerPool::new(worker_count? : Int = 0) -> WorkerPool {
  let h = jni_pool_create(worker_count)
  { handle: h, closed: h == 0UL }
}

///|
/// Shuts down and frees the worker threads. Safe and idempotent.
pub fn WorkerPool::close(self : WorkerPool) -> Unit {
  if self.closed || self.handle == 0UL {
    self.closed = true
    self.handle = 0UL
    return
  }
  let h = self.handle
  self.handle = 0UL
  self.closed = true
  jni_pool_destroy(h)
}

///|
pub fn WorkerPool::is_closed(self : WorkerPool) -> Bool {
  self.closed || self.handle == 0UL
}

///|
pub fn WorkerPool::worker_count(self : WorkerPool) -> Int {
  if self.is_closed() {
    0
  } else {
    jni_pool_worker_count(self.handle)
  }
}

///|
pub fn WorkerPool::jobs_completed(self : WorkerPool) -> Int64 {
  if self.is_closed() {
    0L
  } else {
    jni_pool_jobs_completed(self.handle)
  }
}

///|
pub fn WorkerPool::last_workers_used(self : WorkerPool) -> Int {
  if self.is_closed() {
    0
  } else {
    jni_pool_last_workers_used(self.handle)
  }
}

///|
/// Runs `BYTE_OP_*` across `src[byte_offset .. byte_offset + byte_len)` into
/// `dst` off the GIL, returning processed byte count or `-1` on invalid bounds.
pub fn WorkerPool::parallel_for_bytes(
  self : WorkerPool,
  src : Bytes,
  dst : FixedArray[Byte],
  op : Int,
  param0? : Int = 0,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 4096,
) -> Int {
  if self.is_closed() || byte_offset < 0 || byte_offset > src.length() {
    return -1
  }
  let n = match byte_len {
    Some(v) => v
    None => src.length() - byte_offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_for_bytes(
    self.handle,
    src,
    dst,
    op,
    param0,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}

///|
/// Runs `BYTE_OP_*` in-place on `buf[byte_offset .. byte_offset + byte_len)`
/// off the GIL, returning processed byte count or `-1` on invalid bounds.
pub fn WorkerPool::parallel_for_bytes_mut(
  self : WorkerPool,
  buf : FixedArray[Byte],
  op : Int,
  param0? : Int = 0,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 4096,
) -> Int {
  if self.is_closed() || byte_offset < 0 || byte_offset > buf.length() {
    return -1
  }
  let n = match byte_len {
    Some(v) => v
    None => buf.length() - byte_offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_for_bytes_mut(
    self.handle,
    buf,
    op,
    param0,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}

///|
/// Runs `BYTE_OP_*` directly on native `DirectBuffer` memory off the GIL
/// without copying through MoonBit heap, returning processed byte count or `-1`.
pub fn WorkerPool::parallel_for_direct_buffer(
  self : WorkerPool,
  src : DirectBuffer,
  dst : DirectBuffer,
  op : Int,
  param0? : Int = 0,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 4096,
) -> Int {
  if self.is_closed() || byte_offset < 0 {
    return -1
  }
  let src_cap = src.capacity()
  let dst_cap = dst.capacity()
  if byte_offset > src_cap || byte_offset > dst_cap {
    return -1
  }
  let avail = if src_cap < dst_cap {
    src_cap - byte_offset
  } else {
    dst_cap - byte_offset
  }
  let n = match byte_len {
    Some(v) => v
    None => avail
  }
  if n < 0 || n > src_cap - byte_offset || n > dst_cap - byte_offset {
    return -1
  }
  let src_addr = src.address()
  let dst_addr = dst.address()
  if src_addr == 0UL || dst_addr == 0UL {
    return -1
  }
  let off64 = byte_offset.to_int64().reinterpret_as_uint64()
  let rc = jni_pool_parallel_for_raw_addr(
    self.handle,
    src_addr + off64,
    dst_addr + off64,
    op,
    param0,
    n,
    min_chunk_bytes,
  )
  keepalive(src.as_jobject())
  keepalive(dst.as_jobject())
  rc
}

///|
/// Runs `F32_OP_*` across `src[offset .. offset + len)` into `dst` off the GIL,
/// returning processed float count or `-1` on invalid bounds.
pub fn WorkerPool::parallel_f32_transform(
  self : WorkerPool,
  src : FixedArray[Float],
  dst : FixedArray[Float],
  op : Int,
  scale? : Float = 1.0,
  bias? : Float = 0.0,
  offset? : Int = 0,
  len? : Int,
  min_chunk? : Int = 1024,
) -> Int {
  if self.is_closed() || offset < 0 || offset > src.length() {
    return -1
  }
  let n = match len {
    Some(v) => v
    None => src.length() - offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_f32_transform(
    self.handle,
    src,
    dst,
    op,
    scale,
    bias,
    offset,
    n,
    min_chunk,
  )
}

///|
/// Computes a deterministic chunked FNV-1a checksum across `data` off the GIL.
pub fn WorkerPool::parallel_bytes_checksum(
  self : WorkerPool,
  data : Bytes,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 16384,
) -> UInt {
  if self.is_closed() || byte_offset < 0 || byte_offset > data.length() {
    return 0U
  }
  let n = match byte_len {
    Some(v) => v
    None => data.length() - byte_offset
  }
  if n < 0 {
    return 0U
  }
  jni_pool_parallel_bytes_checksum(
    self.handle,
    data,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}

///|
/// Runs `BYTE_OP_*` on the shared default worker pool off the GIL.
pub fn parallel_for_bytes(
  src : Bytes,
  dst : FixedArray[Byte],
  op : Int,
  param0? : Int = 0,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 4096,
) -> Int {
  if byte_offset < 0 || byte_offset > src.length() {
    return -1
  }
  let n = match byte_len {
    Some(v) => v
    None => src.length() - byte_offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_for_bytes(
    0UL,
    src,
    dst,
    op,
    param0,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}

///|
/// Runs `BYTE_OP_*` in-place on `buf` using the shared default worker pool off the GIL.
pub fn parallel_for_bytes_mut(
  buf : FixedArray[Byte],
  op : Int,
  param0? : Int = 0,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 4096,
) -> Int {
  if byte_offset < 0 || byte_offset > buf.length() {
    return -1
  }
  let n = match byte_len {
    Some(v) => v
    None => buf.length() - byte_offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_for_bytes_mut(
    0UL,
    buf,
    op,
    param0,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}

///|
/// Runs `F32_OP_*` on the shared default worker pool off the GIL.
pub fn parallel_f32_transform(
  src : FixedArray[Float],
  dst : FixedArray[Float],
  op : Int,
  scale? : Float = 1.0,
  bias? : Float = 0.0,
  offset? : Int = 0,
  len? : Int,
  min_chunk? : Int = 1024,
) -> Int {
  if offset < 0 || offset > src.length() {
    return -1
  }
  let n = match len {
    Some(v) => v
    None => src.length() - offset
  }
  if n < 0 {
    return -1
  }
  jni_pool_parallel_f32_transform(
    0UL,
    src,
    dst,
    op,
    scale,
    bias,
    offset,
    n,
    min_chunk,
  )
}

///|
/// Computes a deterministic chunked FNV-1a checksum on the shared default worker pool.
pub fn parallel_bytes_checksum(
  data : Bytes,
  byte_offset? : Int = 0,
  byte_len? : Int,
  min_chunk_bytes? : Int = 16384,
) -> UInt {
  if byte_offset < 0 || byte_offset > data.length() {
    return 0U
  }
  let n = match byte_len {
    Some(v) => v
    None => data.length() - byte_offset
  }
  if n < 0 {
    return 0U
  }
  jni_pool_parallel_bytes_checksum(
    0UL,
    data,
    byte_offset,
    n,
    min_chunk_bytes,
  )
}
