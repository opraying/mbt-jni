///|
test "NDK host stubs raise unavailable JniError and handle zero window ptrs safely" {
  let obj = @JniRuntime.null_object()

  let mut asset_mgr_unavailable = false
  try {
    ignore(@JniRuntime.asset_manager_from_java(obj))
  } catch {
    e => {
      asset_mgr_unavailable = e.is_unavailable()
      assert_true(!e.is_timeout())
      assert_true(!e.is_cancelled())
      assert_eq(e.domain(), "jni")
      assert_eq(e.message(), "unavailable")
    }
  }
  assert_true(asset_mgr_unavailable)

  let mut open_fd_unavailable = false
  try {
    ignore(@JniRuntime.asset_open_fd(obj, "hello.txt"))
  } catch {
    e => open_fd_unavailable = e.is_unavailable()
  }
  assert_true(open_fd_unavailable)

  let mut read_bytes_unavailable = false
  try {
    ignore(@JniRuntime.asset_read_bytes(obj, "hello.txt"))
  } catch {
    e => read_bytes_unavailable = e.is_unavailable()
  }
  assert_true(read_bytes_unavailable)

  let mut win_unavailable = false
  try {
    ignore(@JniRuntime.native_window_from_surface(obj))
  } catch {
    e => win_unavailable = e.is_unavailable()
  }
  assert_true(win_unavailable)

  assert_true(@JniRuntime.native_window_width(0UL) < 0)
  assert_true(@JniRuntime.native_window_height(0UL) < 0)
  assert_true(@JniRuntime.native_window_format(0UL) < 0)
  assert_true(@JniRuntime.native_window_set_buffers_geometry(0UL, 640, 480, 1) < 0)
  @JniRuntime.native_window_release(0UL)
}
