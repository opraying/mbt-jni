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
/// A MoonBit `Worker` (generated stub `mbt.sub.androidx.work.Worker`);
/// WorkManager's default factory creates it by reflection.
priv struct Echo {
  runs : Ref[Int]
  last : Ref[String]
}

///|
impl @AndroidxWork.WorkerImpl for Echo with do_work(self, host) {
  self.last.val = host.get_input_data().get_string("msg").unwrap_or("")
  self.runs.val = self.runs.val + 1
  @AndroidxWork.ListenableWorker_Result::success()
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
  let runs : Ref[Int] = { val: 0 }
  let last : Ref[String] = { val: "" }
  @AndroidxWork.Worker::register_impl_factory(_ => (
    Echo::{ runs, last } : &@AndroidxWork.WorkerImpl))
  let class_ = match
    context.get_class_loader().load_class(@AndroidxWork.Worker::impl_class_name()) {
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
  ignore(manager.enqueue(request))
  let mut spins = 0
  while runs.val == 0 && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(runs.val, 1)
  assert_eq(last.val, "hi")
}