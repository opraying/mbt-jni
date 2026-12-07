///|
test "WorkerPool raw addr C bridge guards null/invalid bounds" {
  let pool = WorkerPool::new(worker_count=2)
  defer pool.close()
  assert_eq(
    jni_pool_parallel_for_raw_addr(
      pool.handle,
      0UL,
      0UL,
      BYTE_OP_COPY,
      0,
      16,
      4096,
    ),
    -1,
  )
  assert_eq(
    jni_pool_parallel_for_raw_addr(
      default_pool_handle,
      0UL,
      0UL,
      BYTE_OP_FILL,
      0,
      16,
      4096,
    ),
    -1,
  )
}
