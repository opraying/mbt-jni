///|
fn content_context() -> @AndroidContent.Context? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidContent.Context::from_jobject(obj))
  }
}

///|
/// port-status: accepted
test "intent stores an action" {
  if !@JniHarness.on_device() {
    return
  }
  let intent = @AndroidContent.Intent::new_string("android.intent.action.VIEW")
  assert_eq(intent.action(), Some("android.intent.action.VIEW"))
}

///|
/// port-status: smoke
test "SharedPreferences KV helpers round-trip and remove" {
  if !@JniHarness.on_device() {
    return
  }
  match content_context() {
    None => assert_true(false)
    Some(ctx) => {
      @AndroidContent.prefs_set_string(ctx, "w12_str", "hello")
      assert_eq(@AndroidContent.prefs_get_string(ctx, "w12_str"), Some("hello"))
      @AndroidContent.prefs_set_int(ctx, "w12_int", 42)
      assert_eq(@AndroidContent.prefs_get_int(ctx, "w12_int"), 42)
      @AndroidContent.prefs_set_long(ctx, "w12_long", 9000000000L)
      assert_eq(@AndroidContent.prefs_get_long(ctx, "w12_long"), 9000000000L)
      @AndroidContent.prefs_set_bool(ctx, "w12_bool", true)
      assert_eq(@AndroidContent.prefs_get_bool(ctx, "w12_bool"), true)
      @AndroidContent.prefs_remove(ctx, "w12_str")
      assert_eq(
        @AndroidContent.prefs_get_string(ctx, "w12_str", default=Some("dflt")),
        Some("dflt"),
      )
      @AndroidContent.prefs_remove(ctx, "w12_int")
      @AndroidContent.prefs_remove(ctx, "w12_long")
      @AndroidContent.prefs_remove(ctx, "w12_bool")
    }
  }
}

///|
/// port-status: smoke
test "SAF URI helpers write/truncate, query meta/dir, and read range" {
  if !@JniHarness.on_device() {
    return
  }
  match content_context() {
    None => assert_true(false)
    Some(ctx) => {
      let cache_dir = ctx.cache_dir()
      let f = @JavaIo.File::new_file_string(
        Some(cache_dir),
        "mbt_jni_saf_smoke.bin",
      )
      ignore(f.delete())
      let uri = match @AndroidNet.Uri::from_file(f) {
        Some(u) => u
        None => {
          assert_true(false)
          return
        }
      }
      @AndroidContent.write_uri_bytes(ctx, uri, b"0123456789abcdef")
      @AndroidContent.write_uri_bytes(ctx, uri, b"hello")
      assert_eq(@AndroidContent.read_uri_bytes(ctx, uri), b"hello")

      @AndroidContent.write_uri_bytes(ctx, uri, b"0123456789abcdef")
      assert_eq(@AndroidContent.read_uri_range(ctx, uri, 0L, 4), b"0123")
      assert_eq(@AndroidContent.read_uri_range(ctx, uri, 6L, 4), b"6789")
      assert_eq(@AndroidContent.read_uri_range(ctx, uri, 12L, 10), b"cdef")
      assert_eq(@AndroidContent.read_uri_range(ctx, uri, 16L, 4), b"")

      let (_, file_size) = @AndroidContent.query_uri_meta(ctx, uri)
      assert_eq(file_size, Some(16L))

      match @AndroidNet.Uri::from_file(cache_dir) {
        Some(dir_uri) => {
          let (_, dir_size) = @AndroidContent.query_uri_meta(ctx, dir_uri)
          assert_eq(dir_size, None)
          assert_eq(@AndroidContent.query_uri_is_dir(ctx, dir_uri), None)
        }
        None => assert_true(false)
      }
      ignore(f.delete())
    }
  }
}
