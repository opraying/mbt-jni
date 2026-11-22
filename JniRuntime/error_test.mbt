///|
test "JniError.Missing: Show, Debug and Eq without a JVM" {
  let err : @JniRuntime.JniError = Missing
  inspect(err, content="JniError.Missing")
  assert_eq(err, @JniRuntime.JniError::Missing)
  debug_inspect(err, content="JniError.Missing")
  assert_true(err.throwable() is None)
  assert_eq(err.message(), "")
  assert_eq(err.class_name(), "")
  assert_eq(err.stack_trace(), "")
  assert_true(!err.is_instance(b"java/lang/Throwable"))
  assert_true(@JniRuntime.DirectBuffer::alloc(-1) is None)
}
