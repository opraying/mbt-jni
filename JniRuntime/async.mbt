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

///|
/// Suspend the current coroutine for `ms` milliseconds.
pub async fn sleep_ms(ms : Int) -> Unit noraise {
  @async.sleep(ms)
}

///|
/// Yield execution of the current coroutine to other ready tasks.
pub async fn yield_now() -> Unit noraise {
  @async.pause()
}

///|
async fn[X] propagate_cancel(f : async () -> X) -> X {
  let r : Result[X, Error] = try Ok(f()) catch { e => Err(e) }
  if @async.is_being_cancelled() {
    @async.pause()
  }
  match r {
    Ok(v) => v
    Err(e) => raise e
  }
}

///|
/// Run `f` with a timeout of `ms` milliseconds, returning `None` if cancelled by timeout.
pub async fn[X] with_timeout_ms(ms : Int, f : async () -> X) -> X? {
  @async.with_timeout_opt(ms, async fn() { propagate_cancel(f) })
}

///|
/// Run `f` with a timeout of `ms` milliseconds, raising `JniError` (`is_timeout()`)
/// if the deadline expires. Other `JniError`s propagate unchanged.
pub async fn[X] with_timeout(ms : Int, f : async () -> X) -> X raise JniError {
  let r = @async.with_timeout_opt(ms, async fn() { propagate_cancel(f) }) catch {
    e => {
      if @async.is_being_cancelled() {
        @async.pause()
      }
      match e {
        Exception(ex) => raise Exception(ex)
        Missing => raise Missing
        _ => raise Missing
      }
    }
  }
  match r {
    Some(x) => x
    None => raise JniError::timeout()
  }
}

///|
/// Run all async tasks concurrently (optionally bounded by `max_concurrent`)
/// and collect results in order.
pub async fn[X] all_async(
  tasks : ArrayView[async () -> X],
  max_concurrent? : Int,
) -> Array[X] {
  let wrapped : Array[async () -> X] = Array::makei(tasks.length(), fn(i) {
    let f = tasks[i]
    async fn() { propagate_cancel(f) }
  })
  @async.all(wrapped[:], max_concurrent?)
}

///|
/// Run async tasks concurrently and return the first successful result,
/// cancelling remaining tasks.
pub async fn[X] any_async(
  tasks : ArrayView[async () -> X],
  max_concurrent? : Int,
  allow_failure~ : Bool = false,
) -> X {
  let wrapped : Array[async () -> X] = Array::makei(tasks.length(), fn(i) {
    let f = tasks[i]
    async fn() { propagate_cancel(f) }
  })
  @async.any(wrapped[:], max_concurrent?, allow_failure~)
}

///|
/// Run blocking `f` on a worker thread (JVM attaches automatically and releases
/// the GIL per JNI call), suspending the current `@async` task via `CallBox`.
pub async fn[T] run_blocking(
  f : () -> T raise JniError,
) -> T raise JniError {
  let box = CallBox::new()
  let slot : @ref.Ref[Result[T, JniError]?] = @ref.Ref(None)
  jni_async_spawn_box(
    fn(call) { call() },
    fn() {
      let res : Result[T, JniError] = try Ok(f()) catch { e => Err(e) }
      slot.val = Some(res)
    },
    box,
  )
  box.wait() catch {
    e => {
      if @async.is_being_cancelled() {
        @async.pause()
        raise JniError::cancelled()
      }
      match e {
        Exception(ex) => raise Exception(ex)
        Missing => raise Missing
        _ => raise Missing
      }
    }
  }
  match slot.val {
    Some(Ok(v)) => v
    Some(Err(e)) => raise e
    None => raise Missing
  }
}
