///|
/// - **Overlay**: raii-async

///|
/// Construct a `Handler` bound to Android's main `Looper`.
/// Raises `JniError::unavailable()` on non-Android host targets.
pub fn main_handler() -> Handler raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  match Looper::main_looper() {
    Some(looper) => {
      let h = Handler::new_looper(looper)
      @JniRuntime.check_jni()
      h
    }
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
}

///|
/// Returns `true` when executing on Android's main Looper thread (or the host
/// main thread on non-Android hosts).
pub fn is_main_thread() -> Bool {
  if !@JniRuntime.is_android() {
    return @JniRuntime.is_main_thread()
  }
  match Looper::main_looper() {
    Some(looper) => looper.is_current_thread()
    None => @JniRuntime.is_main_thread()
  }
}

///|
/// Post a MoonBit closure `task` onto `self`'s `Looper` queue.
pub fn Handler::post_fn(
  self : Handler,
  task : () -> Unit,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let r = @JavaLang.Runnable::implement(task)
  let ok = self.post(r)
  @JniRuntime.check_jni()
  ok
}

///|
/// Post a MoonBit closure `task` onto `self`'s `Looper` queue after `delay_ms`
/// milliseconds.
pub fn Handler::post_delayed_fn(
  self : Handler,
  delay_ms : Int64,
  task : () -> Unit,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let clamped = if delay_ms < 0L { 0L } else { delay_ms }
  let r = @JavaLang.Runnable::implement(task)
  let ok = self.post_delayed(r, clamped)
  @JniRuntime.check_jni()
  ok
}

///|
/// Post a MoonBit closure `task` at the front of `self`'s `Looper` queue.
pub fn Handler::post_at_front_fn(
  self : Handler,
  task : () -> Unit,
) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let r = @JavaLang.Runnable::implement(task)
  let ok = self.post_at_front_of_queue(r)
  @JniRuntime.check_jni()
  ok
}

///|
/// Schedule `task` on `self` (immediately or after `delay_ms` milliseconds) and
/// return a `@JniRuntime.Subscription` whose `cancel()` removes the pending
/// callback and suppresses execution. Returns a safe cancellable subscription
/// on non-Android hosts.
pub fn Handler::post_cancellable(
  self : Handler,
  delay_ms~ : Int64 = 0L,
  task : () -> Unit,
) -> @JniRuntime.Subscription {
  let active : Ref[Bool] = { val: true, }
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::with_active(fn() { active.val = false }, fn() {
      active.val
    })
  }
  let weak_handler = @JniRuntime.WeakRef::new(self)
  try {
    let r = @JavaLang.Runnable::implement(fn() {
      if active.val {
        active.val = false
        task()
      }
    })
    let weak_r = @JniRuntime.WeakRef::new(r)
    let posted = if delay_ms > 0L {
      self.post_delayed(r, delay_ms)
    } else {
      self.post(r)
    }
    if !posted {
      active.val = false
      return @JniRuntime.Subscription::empty()
    }
    @JniRuntime.Subscription::with_active(
      fn() {
        if active.val {
          active.val = false
          match (weak_handler.get(), weak_r.get()) {
            (Some(h), Some(cb)) => h.remove_callbacks(cb)
            _ => ()
          }
        }
      },
      fn() { active.val },
    )
  } catch {
    _ => {
      active.val = false
      @JniRuntime.Subscription::empty()
    }
  }
}

///|
/// Schedule a one-shot MoonBit closure `task` on Android's main `Looper` after
/// `delay_ms` milliseconds, returning a cancellable `@JniRuntime.Subscription`.
/// Safe on non-Android hosts without a JVM.
pub fn post_main_delayed(
  delay_ms : Int64,
  task : () -> Unit,
) -> @JniRuntime.Subscription {
  let active : Ref[Bool] = { val: true, }
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::with_active(fn() { active.val = false }, fn() {
      active.val
    })
  }
  let h = main_handler() catch {
    _ => {
      active.val = false
      return @JniRuntime.Subscription::empty()
    }
  }
  h.post_cancellable(delay_ms~, task)
}

///|
/// Register a MoonBit cancel callback on `self` and return a
/// `@JniRuntime.Subscription` whose `cancel()` suppresses delivery. Safe on
/// non-Android hosts without a JVM.
pub fn CancellationSignal::on_cancel(
  self : CancellationSignal,
  handler : () -> Unit,
) -> @JniRuntime.Subscription {
  let active : Ref[Bool] = { val: true, }
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::with_active(fn() { active.val = false }, fn() {
      active.val
    })
  }
  try {
    let listener = CancellationSignal_OnCancelListener::implement(fn() {
      if active.val {
        active.val = false
        handler()
      }
    })
    self.set_on_cancel_listener(listener)
    @JniRuntime.Subscription::with_active(fn() { active.val = false }, fn() {
      active.val
    })
  } catch {
    _ => {
      active.val = false
      @JniRuntime.Subscription::empty()
    }
  }
}
