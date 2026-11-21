///|
test "JniError.Missing: Show, Debug and Eq without a JVM" {
  let err : @JniRuntime.JniError = Missing
  inspect(err, content="JniError.Missing")
  assert_eq(err, @JniRuntime.JniError::Missing)
  debug_inspect(err, content="JniError.Missing")
}
