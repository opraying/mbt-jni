///|
#borrow(box)
extern "C" fn jni_call_box_complete_soon(
  box : @JniRuntime.CallBox,
) -> Unit = "jni_call_box_complete_soon"

///|
async test "already complete does not wait" {
  let box = @JniRuntime.CallBox::new()
  box.complete()
  box.wait()
  assert_true(box.is_ready())
}

///|
async test "foreign thread completes the box" {
  let box = @JniRuntime.CallBox::new()
  jni_call_box_complete_soon(box)
  box.wait()
  assert_true(box.is_ready())
}
