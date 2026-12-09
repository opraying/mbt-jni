///|
#borrow(box_obj)
extern "C" fn jni_test_callbox_race(box_obj : CallBox, iters : Int32) -> Int32 = "jni_test_callbox_race"

///|
#borrow(waker_obj)
extern "C" fn jni_test_waker_race(
  waker_obj : MainLoopWaker,
  iters : Int32,
) -> Int32 = "jni_test_waker_race"

///|
#borrow(box_obj)
extern "C" fn jni_test_host_callbox_wait_gil(box_obj : CallBox) -> Int32 = "jni_test_host_callbox_wait_gil"

///|
extern "C" fn jni_aaudio_input_ring_self_test() -> Int32 = "jni_aaudio_input_ring_self_test"

///|
extern "C" fn jni_test_aaudio_ring_tsan(iters : Int32) -> Int32 = "jni_test_aaudio_ring_tsan"

///|
extern "C" fn jni_test_aaudio_input_ring_tsan(iters : Int32) -> Int32 = "jni_test_aaudio_input_ring_tsan"

///|
extern "C" fn jni_test_worker_pool_close_race(iters : Int32) -> Int32 = "jni_test_worker_pool_close_race"

///|
extern "C" fn jni_async_dispose_flush() -> Unit = "jni_async_dispose_flush"

///|
#borrow(buf)
extern "C" fn jni_bytes_fill_wb(
  buf : FixedArray[Byte],
  len : Int32,
  seed : Int32,
) -> Unit = "jni_bytes_fill"

///|
#borrow(buf)
extern "C" fn jni_bytes_check_wb(
  buf : FixedArray[Byte],
  len : Int32,
  seed : Int32,
) -> Int32 = "jni_bytes_check"

///|
test "JWeak::new and null_object direct local GC lifecycle on host" {
  let nil1 = null_object()
  let nil2 = null_object()
  assert_true(physical_equal(nil1, nil2))
  assert_eq(jni_object_peer(nil1), 0UL)
  // Direct local JWeak (not wrapped in a struct): previously returned NULL and
  // crashed in moonbit_decref(NULL) / moonbit_incref(NULL).
  let w = JWeak::new(nil1)
  let w_copy = w
  assert_true(weak_cleared(w))
  assert_true(weak_cleared(w_copy))
  assert_true(w.upgrade() is None)
  assert_true(w_copy.upgrade() is None)
}

///|
test "MainLoopWaker raw handle and cross-thread wake vs close stress" {
  let count : Ref[Int32] = { val: 0, }
  let waker = MainLoopWaker::new(fn() { count.val = count.val + 1 })
  let raw = waker.retain_raw()
  assert_true(raw != 0UL)
  MainLoopWaker::wake_raw(raw)
  ignore(drain_wakers())
  assert_eq(count.val, 1)
  // After closing, wake_raw on the retained raw handle must remain a safe no-op.
  waker.close()
  assert_true(!waker.is_active())
  MainLoopWaker::wake_raw(raw)
  ignore(drain_wakers())
  assert_eq(count.val, 1)
  MainLoopWaker::release_raw(raw)

  let race_waker = MainLoopWaker::new(fn() { count.val = count.val + 1 })
  assert_eq(jni_test_waker_race(race_waker, 500), 1)
  assert_true(!race_waker.is_active())
  assert_eq(race_waker.retain_raw(), 0UL)
  ignore(drain_wakers())
}

///|
test "CallBox raw handle, cross-thread complete race, and host GIL wait wakeup" {
  let box1 = CallBox::new()
  let raw = box1.retain_raw()
  assert_true(raw != 0UL)
  CallBox::complete_raw(raw)
  CallBox::release_raw(raw)
  assert_true(box1.is_ready())

  let box2 = CallBox::new()
  assert_eq(jni_test_callbox_race(box2, 500), 1)
  assert_true(box2.is_ready())

  // Proves jni_call_box_wait_ms releases g_host_gil around poll() so a worker
  // acquiring the host GIL can complete the box without deadlocking.
  let box3 = CallBox::new()
  assert_eq(jni_test_host_callbox_wait_gil(box3), 1)
  assert_true(box3.is_ready())
}

///|
test "AAudio output and input rings pass wrap clamp and TSan SPSC stress" {
  assert_eq(jni_aaudio_ring_self_test(), 1)
  assert_eq(jni_aaudio_input_ring_self_test(), 1)
  assert_eq(jni_test_aaudio_ring_tsan(1500), 1)
  assert_eq(jni_test_aaudio_input_ring_tsan(1500), 1)
}

///|
fn make_and_drop_worker_pool() -> Int32 {
  let pool = WorkerPool::new(worker_count=2)
  let src = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  let dst : FixedArray[Byte] = FixedArray::make(8, b'\x00')
  let n = pool.parallel_for_bytes(
    src,
    dst,
    BYTE_OP_XOR,
    param0=0xFF,
    min_chunk_bytes=2147483647,
  )
  // Intentionally do not call pool.close(): exercises pool_handle_finalize ->
  // async background dispose worker cleanly.
  if n == 8 && dst[0] == b'\xFE' && dst[7] == b'\xF7' {
    1
  } else {
    0
  }
}

///|
test "WorkerPool close race, signed-wrap chunk guard, and GC async dispose" {
  assert_eq(jni_test_worker_pool_close_race(200), 1)
  let pool = WorkerPool::new(worker_count=2)
  let src = Bytes::makei(64, i => (i & 0xFF).to_byte())
  let dst : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  // Extreme positive and negative min_chunk_bytes must never wrap signed ints.
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      BYTE_OP_XOR,
      param0=0x55,
      min_chunk_bytes=2147483647,
    ),
    64,
  )
  assert_eq(dst[0], b'\x55')
  assert_eq(
    pool.parallel_for_bytes(
      src,
      dst,
      BYTE_OP_XOR,
      param0=0x55,
      min_chunk_bytes=-1,
    ),
    64,
  )
  assert_eq(dst[1], b'\x54')
  let cksum = pool.parallel_bytes_checksum(src, min_chunk_bytes=2147483647)
  assert_true(cksum != 0U)
  pool.close()
  assert_true(pool.is_closed())
  assert_eq(pool.parallel_for_bytes(src, dst, BYTE_OP_XOR, param0=0x55), -1)

  assert_eq(make_and_drop_worker_pool(), 1)
  jni_async_dispose_flush()
}

///|
test "FieldCell cls_obj pin and MemberCell release_args cleanup" {
  let fc = FieldCell::make(b"java/lang/Object", b"x", b"I", false)
  assert_true(physical_equal(fc.cls_obj, null_object()))
  assert_true(!fc.ready)

  let mc = MemberCell::make(b"java/lang/Object", b"m", b"(I)V", false)
  let args = mc.borrow_args(1)
  args.set_i32(0, 123)
  mc.release_args()
  let reused = mc.borrow_args(1)
  assert_eq(reused.get_i32(0), 123)
  mc.release_args()
}

///|
test "array.c element-vs-byte slice bounds, bytes_fill bounds, and safe APIs" {
  let obj = null_object()
  let buf8 = b"\x00\x01\x02\x03\x04\x05\x06\x07"
  // kind=5 is i64 (8 bytes/elem): len=2 requires 16 bytes > 8-byte buffer.
  assert_eq(jni_array_region_slice(obj, 5, 0, buf8, 0, 2, 0), -1)
  // kind=4 is i32 (4 bytes/elem): offset=4 leaves 4 bytes < 2*4=8 bytes.
  assert_eq(jni_array_region_slice(obj, 4, 0, buf8, 4, 2, 0), -1)
  // Invalid kind must be rejected.
  assert_eq(jni_array_region_slice(obj, 99, 0, buf8, 0, 1, 0), -1)
  // Whole-region bounds check: 2 * 8B > 8B.
  assert_eq(jni_array_region(obj, 5, 0, buf8, 2, 0), -1)

  // jni_bytes_fill / jni_bytes_check must reject len > Moonbit_array_length(buf).
  let small : FixedArray[Byte] = FixedArray::make(4, b'\x00')
  jni_bytes_fill_wb(small, 16, 1)
  assert_eq(small[0], b'\x00')
  jni_bytes_fill_wb(small, 4, 7)
  assert_eq(jni_bytes_check_wb(small, 4, 7), 1)
  assert_eq(jni_bytes_check_wb(small, 16, 7), 0)

  // Safe non-Bytes-mutating APIs on host.
  let out_u8 : FixedArray[Byte] = FixedArray::make(4, b'\xAA')
  boolean_array_get_into(obj, 0, out_u8)
  byte_array_get_into(obj, 0, out_u8)
  assert_true(!direct_buffer_copy_to_fixed_bytes(obj, 0L, out_u8))
  let dummy : DirectBuffer = { obj, addr: 0UL, cap: 4, }
  assert_true(!dummy.read_into_bytes(0, out_u8))
  assert_true(dummy.to_bytes() is None)
  assert_eq(jni_byte_array_read_new(obj, 0, 3).length(), 3)
  assert_eq(jni_byte_array_read_new(obj, 0, 0).length(), 0)
  // 32-bit / negative capacity rejection for DirectBuffer.
  assert_true(new_direct_byte_buffer(1UL, -1L) is None)
}

///|
test "NativeWindow and AAudio host handle stubs report closed safely" {
  let obj = null_object()
  let mut unavailable = false
  ignore(NativeWindow::from_surface(obj)) catch {
    e => unavailable = e.is_unavailable()
  }
  assert_true(unavailable)
  let nw_h = jni_ndk_nw_from_surface(obj)
  assert_eq(jni_ndk_nw_is_closed(nw_h), 1)
  assert_eq(jni_ndk_nw_width(nw_h), -1)
  assert_eq(jni_ndk_nw_height(nw_h), -1)
  assert_eq(jni_ndk_nw_format(nw_h), -1)
  assert_eq(jni_ndk_nw_raw_ptr(nw_h), 0UL)
  jni_ndk_nw_close(nw_h)

  let out_h = jni_aaudio_open(48000, 2, 1024, 0)
  assert_eq(jni_aaudio_is_closed(out_h), 1)
  jni_aaudio_close(out_h)

  let in_h = jni_aaudio_input_open(48000, 1, 1024, 0, 0)
  assert_eq(jni_aaudio_input_is_closed(in_h), 1)
  jni_aaudio_input_close(in_h)
}

///|
extern "C" fn jni_test_call_raw_hook_on_thread(
  fn_addr : UInt64,
  user_data : UInt64,
  times : Int32,
) -> Int32 = "jni_test_call_raw_hook_on_thread"

///|
test "MainLoopWaker is zero-GIL and its raw C trampoline works from a foreign thread" {
  ignore(drain_wakers())
  let base_sources = gil_source_count()
  let base_violations = affinity_violation_count()
  let count : Ref[Int32] = { val: 0, }
  let waker = MainLoopWaker::new(fn() { count.val = count.val + 1 })
  // Creating / waking a waker registers no GIL source.
  assert_eq(gil_source_count(), base_sources)
  waker.wake()
  assert_eq(gil_source_count(), base_sources)
  ignore(drain_wakers())
  assert_eq(count.val, 1)

  let fn_addr = MainLoopWaker::wake_raw_fn_addr()
  assert_true(fn_addr != 0UL)
  let raw = waker.retain_raw()
  assert_true(raw != 0UL)
  assert_eq(jni_test_call_raw_hook_on_thread(fn_addr, raw, 100), 0)
  assert_eq(gil_source_count(), base_sources)
  ignore(drain_wakers())
  assert_eq(count.val, 2) // 100 foreign wakes coalesced into one
  waker.close()
  assert_eq(jni_test_call_raw_hook_on_thread(fn_addr, raw, 10), 0)
  ignore(drain_wakers())
  assert_eq(count.val, 2) // closed: no-op until release_raw
  MainLoopWaker::release_raw(raw)
  assert_eq(gil_source_count(), base_sources)
  assert_eq(affinity_violation_count(), base_violations)
}
