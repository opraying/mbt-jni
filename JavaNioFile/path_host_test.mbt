///|
test "Path::from_string raises Missing or unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut caught = false
  try {
    ignore(@JavaNioFile.Path::from_string("/tmp/mbt-jni-host-check"))
  } catch {
    e => caught = e.is_unavailable()
  }
  assert_true(caught)
}
