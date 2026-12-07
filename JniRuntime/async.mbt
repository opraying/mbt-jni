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
#borrow(fds)
extern "C" fn jni_call_box_pipe_open(fds : FixedArray[UInt64]) -> Int32 = "jni_call_box_pipe_open"

///|
extern "C" fn jni_call_box_pipe_close(fd : UInt64) -> Unit = "jni_call_box_pipe_close"

///|
#cfg(not(platform="windows"))
extern "C" fn jni_call_box_fd_from_bits(bits : UInt64) -> @types.Fd = "jni_call_box_fd_from_bits"

///|
#cfg(platform="windows")
extern "C" fn jni_call_box_fd_from_bits(bits : UInt64) -> @types.Fd = "jni_call_box_fd_from_bits"

///|
#borrow(box)
extern "C" fn jni_call_box_arm(box : CallBox, fd : UInt64) -> Int32 = "jni_call_box_arm"

///|
#borrow(box)
extern "C" fn jni_call_box_disarm(box : CallBox) -> Unit = "jni_call_box_disarm"

///|
/// Same-thread complete. For cross-thread foreign completion, call
/// `retain_raw()` on the MoonBit thread and pass the returned raw handle to
/// `CallBox::complete_raw` / `CallBox::release_raw` (or the C symbols
/// `jni_call_box_complete_raw` / `jni_call_box_release_raw`).
#borrow(box)
pub extern "C" fn CallBox::complete(box : CallBox) -> Unit = "jni_call_box_complete"

///|
/// Retain a raw refcounted native handle (`UInt64`) for cross-thread foreign
/// completion. Every non-zero handle MUST eventually be released via
/// `CallBox::release_raw` (or `jni_call_box_release_raw`).
#borrow(box)
pub extern "C" fn CallBox::retain_raw(box : CallBox) -> UInt64 = "jni_call_box_retain_raw"

///|
/// Complete a raw handle obtained from `CallBox::retain_raw`. Safe from any
/// non-MoonBit thread without touching the MoonBit GC heap or GIL.
pub extern "C" fn CallBox::complete_raw(raw : UInt64) -> Unit = "jni_call_box_complete_raw"

///|
/// Release a raw handle obtained from `CallBox::retain_raw`. Safe from any
/// thread.
pub extern "C" fn CallBox::release_raw(raw : UInt64) -> Unit = "jni_call_box_release_raw"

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
pub async fn CallBox::wait(self : CallBox) -> Unit {
  if self.is_ready() {
    return
  }
  let fds : FixedArray[UInt64] = [0UL, 0UL]
  if jni_call_box_pipe_open(fds) != 0 {
    fail("CallBox::wait: pipe open failed")
  }
  let r_fd = jni_call_box_fd_from_bits(fds[0])
  let w_bits = fds[1]
  let r = {
    errdefer jni_call_box_pipe_close(w_bits)
    @raw_fd.RawFdStream(r_fd)
  }
  defer {
    jni_call_box_disarm(self)
    jni_call_box_pipe_close(w_bits)
    r.close()
  }
  if jni_call_box_arm(self, w_bits) == 0 {
    ignore(r.read_exactly(1))
  }
}

///|
/// Suspend the current coroutine for `ms` milliseconds.
pub async fn sleep_ms(ms : Int32) -> Unit noraise {
  @async.sleep(ms)
}

///|
/// Yield execution of the current coroutine to other ready tasks.
pub async fn yield_now() -> Unit noraise {
  @async.pause()
}

///|
async fn[X] propagate_cancel(f : async () -> X) -> X {
  let r : Result[X, Error] = Ok(f()) catch { e => Err(e) }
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
pub async fn[X] with_timeout_ms(ms : Int32, f : async () -> X) -> X? {
  @async.with_timeout_opt(ms, async fn() { propagate_cancel(f) })
}

///|
/// Run `f` with a timeout of `ms` milliseconds, raising `JniError` (`is_timeout()`)
/// if the deadline expires. Other `JniError`s propagate unchanged.
pub async fn[X] with_timeout(ms : Int32, f : async () -> X) -> X raise JniError {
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
  max_concurrent? : Int32,
) -> Array[X] {
  match max_concurrent {
    None => {
      let wrapped : Array[async () -> X] = Array::makei(tasks.length(), fn(i) {
        let f = tasks[i]
        async fn() { propagate_cancel(f) }
      })
      @async.all(wrapped[:])
    }
    Some(limit) => {
      let eff = if limit < 1 { 1 } else { limit }
      let sem = @async.Semaphore(eff)
      let results : Array[X?] = Array::make(tasks.length(), None)
      @async.with_task_group(fn(tg) {
        for i in 0..<tasks.length() {
          let f = tasks[i]
          tg.spawn_bg(async fn() {
            sem.acquire()
            defer sem.release()
            results[i] = Some(propagate_cancel(f))
          })
        }
      })
      results.map(fn(r) {
        match r {
          Some(v) => v
          None => abort("all_async: incomplete task result")
        }
      })
    }
  }
}

///|
/// Run async tasks concurrently and return the first successful result,
/// cancelling remaining tasks.
pub async fn[X] any_async(
  tasks : ArrayView[async () -> X],
  max_concurrent? : Int32,
  allow_failure~ : Bool = false,
) -> X {
  let sem : @async.Semaphore? = match max_concurrent {
    None => None
    Some(limit) => Some(@async.Semaphore(if limit < 1 { 1 } else { limit }))
  }
  let wrapped : Array[async () -> X] = Array::makei(tasks.length(), fn(i) {
    let f = tasks[i]
    match sem {
      None => async fn() { propagate_cancel(f) }
      Some(s) =>
        async fn() {
          s.acquire()
          defer s.release()
          propagate_cancel(f)
        }
    }
  })
  @async.any(wrapped[:], allow_failure~)
}

///|
/// Run blocking `f` on a worker thread (JVM attaches automatically and releases
/// the GIL per JNI call), suspending the current `@async` task via `CallBox`.
pub async fn[T] run_blocking(f : () -> T raise JniError) -> T raise JniError {
  let box = CallBox::new()
  let slot : @ref.Ref[Result[T, JniError]?] = @ref.Ref(None)
  errdefer {
    slot.val = None
  }
  jni_async_spawn_box(
    fn(call) { call() },
    fn() {
      let res : Result[T, JniError] = Ok(f()) catch { e => Err(e) }
      slot.val = Some(res)
    },
    box,
  )
  box.wait() catch {
    e =>
      if slot.val is None {
        match e {
          Exception(ex) => raise Exception(ex)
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

///|
/// Bounded or unbounded cooperative MPMC async queue backed by `moonbitlang/core/async`.
pub struct AsyncQueue[X] {
  priv inner : @async.Queue[X]
}

///|
pub fn[X] AsyncQueue::unbounded() -> AsyncQueue[X] {
  { inner: @async.Queue(kind=Unbounded), }
}

///|
pub fn[X] AsyncQueue::bounded(capacity : Int32) -> AsyncQueue[X] {
  { inner: @async.Queue(kind=Blocking(capacity)), }
}

///|
pub fn[X] AsyncQueue::discard_oldest(capacity : Int32) -> AsyncQueue[X] {
  { inner: @async.Queue(kind=DiscardOldest(capacity)), }
}

///|
pub fn[X] AsyncQueue::discard_latest(capacity : Int32) -> AsyncQueue[X] {
  { inner: @async.Queue(kind=DiscardLatest(capacity)), }
}

///|
pub async fn[X] AsyncQueue::put(self : AsyncQueue[X], item : X) -> Unit {
  self.inner.put(item)
}

///|
pub fn[X] AsyncQueue::try_put(self : AsyncQueue[X], item : X) -> Bool raise {
  self.inner.try_put(item)
}

///|
pub async fn[X] AsyncQueue::get(self : AsyncQueue[X]) -> X {
  self.inner.get()
}

///|
pub fn[X] AsyncQueue::try_get(self : AsyncQueue[X]) -> X? raise {
  self.inner.try_get()
}

///|
pub fn[X] AsyncQueue::close(
  self : AsyncQueue[X],
  clear~ : Bool = false,
) -> Unit {
  self.inner.close(clear~)
}

///|
/// Handle to a task spawned in an `AsyncScope`.
pub struct AsyncTask[X] {
  priv inner : @async.Task[X]
}

///|
pub async fn[X] AsyncTask::wait(self : AsyncTask[X]) -> X {
  self.inner.wait()
}

///|
pub fn[X] AsyncTask::try_wait(self : AsyncTask[X]) -> X? raise {
  self.inner.try_wait()
}

///|
pub fn[X] AsyncTask::cancel(self : AsyncTask[X]) -> Unit {
  self.inner.cancel()
}

///|
/// Structured-concurrency task scope wrapping `@async.TaskGroup`.
pub struct AsyncScope {
  priv inner : @async.TaskGroup
}

///|
#callsite(autofill(loc))
pub fn[X] AsyncScope::spawn(
  self : AsyncScope,
  f : async () -> X,
  no_wait~ : Bool = false,
  allow_failure~ : Bool = false,
  loc~ : SourceLoc,
) -> AsyncTask[X] {
  { inner: self.inner.spawn(f, no_wait~, allow_failure~, loc~), }
}

///|
#callsite(autofill(loc))
pub fn AsyncScope::spawn_bg(
  self : AsyncScope,
  f : async () -> Unit,
  no_wait~ : Bool = true,
  allow_failure~ : Bool = false,
  loc~ : SourceLoc,
) -> Unit {
  self.inner.spawn_bg(f, no_wait~, allow_failure~, loc~)
}

///|
pub fn AsyncScope::add_defer(
  self : AsyncScope,
  f : async () -> Unit nocancel,
) -> Unit {
  self.inner.add_defer(f)
}

///|
pub async fn AsyncScope::return_immediately(self : AsyncScope) -> Unit noraise {
  self.inner.return_immediately()
}

///|
/// Execute `f` inside a structured `AsyncScope`, waiting for child tasks before returning.
pub async fn with_async_scope(f : async (AsyncScope) -> Unit) -> Unit {
  @async.with_task_group(async fn(tg) { f({ inner: tg, }) })
}
