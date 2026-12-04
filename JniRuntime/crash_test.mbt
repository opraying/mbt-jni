///|
test "crash report persistence round-trips and unlinks on host" {
  let path = "/tmp/mbt-jni-crash-test-report.json"
  ignore(@JniRuntime.take_last_crash_report(path))
  assert_eq(@JniRuntime.take_last_crash_report(path), None)

  @JniRuntime.set_crash_log_path(path)
  let sample = "{\"kind\":\"native_panic\",\"reason\":\"test\",\"frames\":[{\"lib\":\"libmbt_test.so\",\"offset\":\"0x1234\"}]}\n"
  @JniRuntime.record_java_crash_json(sample)

  assert_eq(@JniRuntime.take_last_crash_report(path), Some(sample))
  // Second take must return None because the file was atomically unlinked.
  assert_eq(@JniRuntime.take_last_crash_report(path), None)
  @JniRuntime.set_crash_log_path("")
}
