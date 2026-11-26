///|
/// Guava `ListenableFuture` and Kotlin suspend calls through
/// `@JniRuntime.future_*` / `call_suspend` (the classes ship with androidx).

///|
fn jstr(s : String) -> @JniRuntime.JObject raise {
  match @JniRuntime.jstring(s) {
    Some(o) => o
    None => raise @JniRuntime.JniError::Missing
  }
}

///|
fn str_of(o : @JniRuntime.JObject?) -> String {
  match o {
    Some(obj) => obj.to_string()
    None => "null"
  }
}

///|
/// The error text (`Throwable.toString()`), or "ok:<value>".
fn outcome(f : () -> @JniRuntime.JObject? raise) -> String {
  try f() catch {
    @JniRuntime.JniError::Exception(ex) => ex.to_string()
    e => e.to_string()
  } noraise {
    v => "ok:" + str_of(v)
  }
}

///|
/// `new Thread(task).start()`: runs `task` on a fresh Java thread.
fn on_java_thread(task : () -> Unit) -> Unit raise {
  let run = @JniRuntime.runnable(task)
  let ctor = @JniRuntime.lookup_member(
    b"java/lang/Thread", b"<init>", b"(Ljava/lang/Runnable;)V", false,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, run)
  let made = ctor.invoke_new(args)
  // Args hold raw handles: keep the Runnable alive past the call.
  @JniRuntime.keepalive(run)
  let thread = match made {
    Some(t) => t
    None => raise @JniRuntime.JniError::Missing
  }
  @JniRuntime.lookup_member(b"java/lang/Thread", b"start", b"()V", false).invoke_void(
    thread,
    @JniRuntime.Args::make(0),
  )
  @JniRuntime.check_jni()
}

///|
/// `Args` slots hold raw handles, so each object put in one is kept alive
/// until the call that reads it has returned.
fn[T] then_keep(result : T, obj : @JniRuntime.JObject) -> T {
  @JniRuntime.keepalive(obj)
  result
}

///|
fn[T] then_keep_opt(result : T, obj : @JniRuntime.JObject?) -> T {
  match obj {
    Some(o) => @JniRuntime.keepalive(o)
    None => ()
  }
  result
}

///|
/// work-runtime's `SettableFuture` (an AbstractFuture / ListenableFuture).
fn settable() -> @JniRuntime.JObject raise {
  let create = @JniRuntime.lookup_member(
    b"androidx/work/impl/utils/futures/SettableFuture", b"create", b"()Landroidx/work/impl/utils/futures/SettableFuture;",
    true,
  )
  match create.invoke_static_obj(@JniRuntime.Args::make(0)) {
    Some(f) => f
    None => raise @JniRuntime.JniError::Missing
  }
}

///|
fn settable_set(
  future : @JniRuntime.JObject,
  value : @JniRuntime.JObject,
) -> Bool {
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, value)
  @JniRuntime.lookup_member(
    b"androidx/work/impl/utils/futures/SettableFuture", b"set", b"(Ljava/lang/Object;)Z",
    false,
  ).invoke_bool(future, args)
  |> then_keep(value)
}

///|
fn settable_fail(
  future : @JniRuntime.JObject,
  error : @JniRuntime.JObject,
) -> Bool {
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, error)
  @JniRuntime.lookup_member(
    b"androidx/work/impl/utils/futures/SettableFuture", b"setException", b"(Ljava/lang/Throwable;)Z",
    false,
  ).invoke_bool(future, args)
  |> then_keep(error)
}

///|
/// port-status: smoke
test "ListenableFuture: listener, get with timeout, failure" {
  if !@JniHarness.on_device() {
    return
  }
  let future = settable()
  let done : Ref[Int32] = { val: 0, }
  @JniRuntime.future_on_done(future, () => done.val = done.val + 1)
  assert_false(@JniRuntime.future_done(future))
  // Not complete: get times out.
  let t0 = @JniHarness.now_ns()
  let timed_out = outcome(() => @JniRuntime.future_get(future, 50L))
  let waited_ms = (@JniHarness.now_ns() - t0) / 1000000L
  assert_true(timed_out.has_prefix("java.util.concurrent.TimeoutException"))
  assert_true(waited_ms >= 40L)
  assert_eq(done.val, 0)
  // Completed on a Java thread: the listener runs there, get returns.
  on_java_thread(() => {
    ignore(settable_set(future, jstr("forty-two")) catch { _ => false })
  })
  assert_eq(
    outcome(() => @JniRuntime.future_get(future, 5000L)),
    "ok:forty-two",
  )
  let mut spins = 0
  while done.val == 0 && spins < 100 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_eq(done.val, 1)
  // Already complete: the listener runs now, on this thread.
  @JniRuntime.future_on_done(future, () => done.val = done.val + 10)
  assert_eq(done.val, 11)
  // A failed future raises the ExecutionException.
  let failed = settable()
  assert_true(
    settable_fail(
      failed,
      @JavaLang.IllegalStateException::new_string("boom").as_jobject(),
    ),
  )
  let text = outcome(() => @JniRuntime.future_get(failed, 1000L))
  assert_true(text.has_prefix("java.util.concurrent.ExecutionException"))
  assert_true(text.contains("boom"))
}

///|
/// port-status: smoke
test "WorkManager Operation result future completes" {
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
  let manager = @AndroidxWork.WorkManager::get_instance(context)
  // Cancelling an unknown tag is a no-op operation that still completes.
  let op = manager.cancel_all_work_by_tag("mbt-future-probe")
  let result = op.result().as_jobject()
  let value = @JniRuntime.future_get(result, 5000L)
  assert_true(@JniRuntime.future_done(result))
  assert_true(str_of(value).contains("SUCCESS"))
}

///|
fn deferred(
  value : @JniRuntime.JObject?,
  complete : Bool,
) -> @JniRuntime.JObject raise {
  let args = @JniRuntime.Args::make(1)
  let made = if complete {
    match value {
      Some(v) => args.set_obj(0, v)
      None => ()
    }
    @JniRuntime.lookup_member(
      b"kotlinx/coroutines/CompletableDeferredKt", b"CompletableDeferred", b"(Ljava/lang/Object;)Lkotlinx/coroutines/CompletableDeferred;",
      true,
    ).invoke_static_obj(args)
    |> then_keep_opt(value)
  } else {
    // CompletableDeferred(parent = null)
    @JniRuntime.lookup_member(
      b"kotlinx/coroutines/CompletableDeferredKt", b"CompletableDeferred", b"(Lkotlinx/coroutines/Job;)Lkotlinx/coroutines/CompletableDeferred;",
      true,
    ).invoke_static_obj(args)
  }
  match made {
    Some(d) => d
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.JniError::Missing
    }
  }
}

///|
/// `suspend fun Deferred<T>.await(): T` as the JVM sees it.
fn await_deferred(
  d : @JniRuntime.JObject,
  continuation : @JniRuntime.JObject,
) -> @JniRuntime.JObject? raise {
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, continuation)
  let value = @JniRuntime.lookup_member(
    b"kotlinx/coroutines/Deferred", b"await", b"(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
    false,
  ).invoke_obj(d, args)
  @JniRuntime.keepalive(continuation)
  @JniRuntime.check_jni()
  value
}

///|
fn complete_deferred(
  d : @JniRuntime.JObject,
  value : @JniRuntime.JObject,
) -> Unit {
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, value)
  ignore(
    @JniRuntime.lookup_member(
      b"kotlinx/coroutines/CompletableDeferred", b"complete", b"(Ljava/lang/Object;)Z",
      false,
    ).invoke_bool(d, args),
  )
  @JniRuntime.keepalive(value)
}

///|
fn fail_deferred(d : @JniRuntime.JObject, error : @JniRuntime.JObject) -> Unit {
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, error)
  ignore(
    @JniRuntime.lookup_member(
      b"kotlinx/coroutines/CompletableDeferred", b"completeExceptionally", b"(Ljava/lang/Throwable;)Z",
      false,
    ).invoke_bool(d, args),
  )
  @JniRuntime.keepalive(error)
}

///|
/// port-status: smoke
test "Kotlin suspend calls: immediate, suspended, delay, failure, timeout" {
  if !@JniHarness.on_device() {
    return
  }
  // Already complete: await returns without suspending.
  let ready = deferred(Some(jstr("ready")), true)
  assert_eq(
    outcome(() => @JniRuntime.call_suspend(c => await_deferred(ready, c), 1000)),
    "ok:ready",
  )
  // Suspends; completed later on a Java thread, which resumes the continuation.
  let later = deferred(None, false)
  on_java_thread(fn() {
    @JniHarness.sleep_ms(30)
    complete_deferred(later, jstr("later")) catch {
      _ => ()
    }
  })
  assert_eq(
    outcome(() => @JniRuntime.call_suspend(c => await_deferred(later, c), 5000)),
    "ok:later",
  )
  // kotlinx.coroutines.delay: resumed by the coroutine default executor.
  let t0 = @JniHarness.now_ns()
  let slept = outcome(() => {
    @JniRuntime.call_suspend(
      c => {
        let args = @JniRuntime.Args::make(2)
        args.set_i64(0, 60L)
        args.set_obj(1, c)
        let r = @JniRuntime.lookup_member(
          b"kotlinx/coroutines/DelayKt", b"delay", b"(JLkotlin/coroutines/Continuation;)Ljava/lang/Object;",
          true,
        ).invoke_static_obj(args)
        @JniRuntime.keepalive(c)
        @JniRuntime.check_jni()
        r
      },
      5000,
    )
  })
  let slept_ms = (@JniHarness.now_ns() - t0) / 1000000L
  assert_eq(slept, "ok:kotlin.Unit")
  assert_true(slept_ms >= 50L)
  // Fails while suspended: resumeWith gets Result.Failure.
  let doomed = deferred(None, false)
  on_java_thread(fn() {
    @JniHarness.sleep_ms(30)
    fail_deferred(
      doomed,
      @JavaLang.IllegalStateException::new_string("late boom").as_jobject(),
    )
  })
  let late = outcome(() => {
    @JniRuntime.call_suspend(c => await_deferred(doomed, c), 5000)
  })
  assert_true(late.has_prefix("java.lang.IllegalStateException"))
  assert_true(late.contains("late boom"))
  // Already failed: await throws synchronously.
  let failed = deferred(None, false)
  fail_deferred(
    failed,
    @JavaLang.IllegalStateException::new_string("early").as_jobject(),
  )
  let early = outcome(() => {
    @JniRuntime.call_suspend(c => await_deferred(failed, c), 1000)
  })
  assert_true(early.has_prefix("java.lang.IllegalStateException"))
  // Never completes: the timeout raises Missing.
  let never = deferred(None, false)
  assert_eq(
    outcome(() => @JniRuntime.call_suspend(c => await_deferred(never, c), 50)),
    "JniError.Missing",
  )
  complete_deferred(never, jstr("too late"))
}
