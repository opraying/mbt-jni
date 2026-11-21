///|
fn harness_context() -> @AndroidContent.Context? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidContent.Context::from_jobject(obj))
  }
}

///|
fn static_int(class_name : Bytes, name : Bytes) -> Int {
  @JniRuntime.lookup_member(class_name, name, b"()I", true).invoke_static_i32(
    @JniRuntime.Args::make(0),
  )
}

///|
/// port-status: smoke
test "WorkManager runs a one-time request with input data" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match harness_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let class_ = match context.get_class_loader().load_class("research.mbt.testharness.ProbeWorker") {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  // Initialized by androidx.startup's provider (merged manifest).
  assert_true(@AndroidxWork.WorkManager::is_initialized())
  let manager = @AndroidxWork.WorkManager::get_instance_context(context)
  let input = @AndroidxWork.Data_Builder::new().put_string("msg", Some("hi")).build()
  assert_eq(input.get_string("msg"), Some("hi"))
  let request = @AndroidxWork.OneTimeWorkRequest_Builder::new(class_)
    .set_input_data(input)
    .build()
  assert_eq(request.get_string_id().length(), 36)
  let before = static_int(b"research/mbt/testharness/ProbeWorker", b"runCount")
  ignore(manager.enqueue(request))
  let mut spins = 0
  while static_int(b"research/mbt/testharness/ProbeWorker", b"runCount") == before && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(static_int(b"research/mbt/testharness/ProbeWorker", b"runCount"), before + 1)
  // "hi".hashCode()
  assert_eq(static_int(b"research/mbt/testharness/ProbeWorker", b"inputHash"), 3329)
}