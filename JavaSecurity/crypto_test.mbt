///|
test "JavaSecurity helpers handle empty inputs and fail safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  assert_eq(@JavaSecurity.random_bytes(0), b"")

  let mut checks = 0
  try {
    ignore(@JavaSecurity.random_bytes(-1))
  } catch {
    @JniRuntime.JniError::Missing => checks = checks + 1
    _ => ()
  }
  try {
    ignore(@JavaSecurity.random_bytes(16))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaSecurity.sha1(b"abc"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaSecurity.sha256(b"abc"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaSecurity.sha384(b"abc"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@JavaSecurity.sha512(b"abc"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 6)
}
