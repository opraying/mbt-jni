///|
test "AndroidOs dispatch and cancellation helpers are safe on host" {
  if @JniRuntime.is_android() {
    return
  }
  let nil = @JniRuntime.null_object()
  let h = @AndroidOs.Handler::from_jobject(nil)
  let sig = @AndroidOs.CancellationSignal::from_jobject(nil)

  ignore(@AndroidOs.is_main_thread())

  let mut unavail = false
  ignore(@AndroidOs.main_handler()) catch {
    je => unavail = je.is_unavailable()
  }
  assert_true(unavail)

  unavail = false
  ignore(h.post_fn(fn() { () })) catch {
    je => unavail = je.is_unavailable()
  }
  assert_true(unavail)

  unavail = false
  ignore(h.post_delayed_fn(10L, fn() { () })) catch {
    je => unavail = je.is_unavailable()
  }
  assert_true(unavail)

  unavail = false
  ignore(h.post_at_front_fn(fn() { () })) catch {
    je => unavail = je.is_unavailable()
  }
  assert_true(unavail)

  let sub1 = h.post_cancellable(delay_ms=25L, fn() { () })
  assert_true(sub1.is_active())
  sub1.cancel()
  assert_false(sub1.is_active())

  let sub2 = @AndroidOs.post_main_delayed(50L, fn() { () })
  assert_true(sub2.is_active())
  sub2.cancel()
  assert_false(sub2.is_active())

  let sub3 = sig.on_cancel(fn() { () })
  assert_true(sub3.is_active())
  sub3.cancel()
  assert_false(sub3.is_active())
}

///|
test "AndroidOs process and build helpers return safe defaults on host" {
  if @JniRuntime.is_android() {
    return
  }
  assert_eq(@AndroidOs.sdk_int(), 0)
  assert_false(@AndroidOs.is_sdk_at_least(26))
  assert_true(@AndroidOs.is_sdk_at_least(0))
  assert_eq(@AndroidOs.device_model(), "")
  assert_eq(@AndroidOs.device_manufacturer(), "")
  assert_eq(@AndroidOs.current_pid(), 0)
  assert_eq(@AndroidOs.current_tid(), 0)
  assert_eq(@AndroidOs.current_uid(), 0)
  assert_eq(@AndroidOs.uptime_millis(), 0L)
  assert_eq(@AndroidOs.elapsed_realtime_millis(), 0L)
  assert_false(@AndroidOs.is_external_storage_mounted())
}
