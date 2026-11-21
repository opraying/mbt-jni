///|
/// One blocking platform call (HTTP body, file read, Java callback).
///
/// The Activity entry stays synchronous: ART calls us and we must return
/// so `Looper` can draw. This box is only for the call that would block.
/// A foreign thread (Java executor, or the callback) completes it by
/// calling `jni_call_box_complete` — that write does not touch the
/// MoonBit heap. `wait` suspends on a pipe, same shape as
/// `Objc2Runtime.AsyncBox`.
pub type CallBox

///|
extern "C" fn jni_call_box_new() -> CallBox = "jni_call_box_new"

///|
#borrow(box)
extern "C" fn jni_call_box_is_ready(box : CallBox) -> Int32 = "jni_call_box_is_ready"

///|
#borrow(box)
extern "C" fn jni_call_box_arm(box : CallBox, fd : Int32) -> Int32 = "jni_call_box_arm"

///|
#borrow(box)
extern "C" fn jni_call_box_disarm(box : CallBox) -> Unit = "jni_call_box_disarm"

///|
/// Same-thread complete. Foreign threads call the C symbol directly.
#borrow(box)
pub extern "C" fn CallBox::complete(box : CallBox) -> Unit = "jni_call_box_complete"

///|
/// A box that is not complete yet.
pub fn CallBox::new() -> CallBox {
  jni_call_box_new()
}

///|
/// True once `complete` has run.
pub fn CallBox::is_ready(self : CallBox) -> Bool {
  jni_call_box_is_ready(self) != 0
}

///|
/// Suspend until `complete`. Must run inside `@async`, not on the
/// Android UI thread: this thread is already inside `Looper.loop()`.
pub async fn CallBox::wait(self : CallBox) -> Unit raise {
  if self.is_ready() {
    return
  }
  let (r, w) = @pipe.pipe()
  defer {
    jni_call_box_disarm(self)
    w.close()
    r.close()
  }
  if jni_call_box_arm(self, w.fd()) == 0 {
    ignore(r.read_exactly(1))
  }
}
