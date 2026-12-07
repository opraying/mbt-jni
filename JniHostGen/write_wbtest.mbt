///|
test "JniHostGen write.c reads existing files and handles missing files safely" {
  assert_eq(jni_read_text("_build/definitely-missing-file-for-test.stub"), "")
  let pkg = jni_read_text("JniHostGen/moon.pkg")
  assert_true(pkg.contains("write.c"))
  assert_true(jni_host_dir().length() > 0)
  assert_true(jni_lib_name().length() > 0)
}
