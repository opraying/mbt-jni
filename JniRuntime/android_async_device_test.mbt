///|
fn cf_new() -> @JniRuntime.JObject raise {
  let ctor = @JniRuntime.lookup_member(
    b"java/util/concurrent/CompletableFuture", b"<init>", b"()V", false,
  )
  match ctor.invoke_new(@JniRuntime.Args::make(0)) {
    Some(cf) => cf
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.JniError::Missing
    }
  }
}

///|
fn cf_complete(cf : @JniRuntime.JObject, value : @JniRuntime.JObject) -> Bool {
  let m = @JniRuntime.lookup_member(
    b"java/util/concurrent/CompletableFuture", b"complete", b"(Ljava/lang/Object;)Z",
    false,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, value)
  let ok = m.invoke_bool(cf, args)
  @JniRuntime.keepalive(value)
  ok
}

///|
fn cf_complete_exceptionally(
  cf : @JniRuntime.JObject,
  ex : @JniRuntime.JObject,
) -> Bool {
  let m = @JniRuntime.lookup_member(
    b"java/util/concurrent/CompletableFuture", b"completeExceptionally", b"(Ljava/lang/Throwable;)Z",
    false,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, ex)
  let ok = m.invoke_bool(cf, args)
  @JniRuntime.keepalive(ex)
  ok
}

///|
fn cf_is_cancelled(cf : @JniRuntime.JObject) -> Bool {
  let m = @JniRuntime.lookup_member(
    b"java/util/concurrent/Future", b"isCancelled", b"()Z", false,
  )
  m.invoke_bool(cf, @JniRuntime.Args::make(0))
}

///|
fn new_illegal_arg(msg : String) -> @JniRuntime.JObject raise {
  let text = match @JniRuntime.jstring(msg) {
    Some(s) => s
    None => raise @JniRuntime.JniError::Missing
  }
  let ctor = @JniRuntime.lookup_member(
    b"java/lang/IllegalArgumentException", b"<init>", b"(Ljava/lang/String;)V", false,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, text)
  let made = ctor.invoke_new(args)
  @JniRuntime.keepalive(text)
  match made {
    Some(ex) => ex
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.JniError::Missing
    }
  }
}

///|
fn run_on_java_thread(task : () -> Unit) -> Unit raise {
  let r = @JniRuntime.runnable(task)
  let ctor = @JniRuntime.lookup_member(
    b"java/lang/Thread", b"<init>", b"(Ljava/lang/Runnable;)V", false,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_obj(0, r)
  let made = ctor.invoke_new(args)
  @JniRuntime.keepalive(r)
  let thread = match made {
    Some(t) => t
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.JniError::Missing
    }
  }
  @JniRuntime.lookup_member(b"java/lang/Thread", b"start", b"()V", false).invoke_void(
    thread,
    @JniRuntime.Args::make(0),
  )
  @JniRuntime.check_jni()
}

///|
test "future_get uses cached TimeUnit.MILLISECONDS across timeout and completion" {
  if !@JniHarness.on_device() {
    return
  }
  let cf = cf_new()
  let mut timed_out = false
  ignore(@JniRuntime.future_get(cf, 20L)) catch {
    e => timed_out = e.is_timeout()
  }
  assert_true(timed_out)

  let val = @JniRuntime.jstring("cached-ms").unwrap()
  assert_true(cf_complete(cf, val))

  match @JniRuntime.future_get(cf, 1000L) {
    Some(o) => assert_eq(o.as_string(), "cached-ms")
    None => assert_true(false)
  }
  match @JniRuntime.future_get(cf, 1000L) {
    Some(o) => assert_eq(o.as_string(), "cached-ms")
    None => assert_true(false)
  }
}

///|
test "completable_on_done handles immediate, threaded, and failed CompletableFuture" {
  if !@JniHarness.on_device() {
    return
  }
  let ready = cf_new()
  assert_true(cf_complete(ready, @JniRuntime.jstring("immediate").unwrap()))
  let got = @ref.Ref("")
  let ready_err_none = @ref.Ref(false)
  @JniRuntime.completable_on_done(ready, fn(v, err) {
    ready_err_none.val = err is None
    match v {
      Some(o) => got.val = o.as_string()
      None => ()
    }
  })
  assert_true(ready_err_none.val)
  assert_eq(got.val, "immediate")

  let async_cf = cf_new()
  let async_got = @ref.Ref("")
  let async_err_none = @ref.Ref(false)
  @JniRuntime.completable_on_done(async_cf, fn(v, err) {
    async_err_none.val = err is None
    match v {
      Some(o) => async_got.val = o.as_string()
      None => ()
    }
  })
  run_on_java_thread(fn() {
    @JniHarness.sleep_ms(20)
    ignore(cf_complete(async_cf, @JniRuntime.jstring("threaded").unwrap()))
  })
  let mut spins = 0
  while async_got.val == "" && spins < 100 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_true(async_err_none.val)
  assert_eq(async_got.val, "threaded")

  let failed = cf_new()
  assert_true(cf_complete_exceptionally(failed, new_illegal_arg("bad-input")))
  let err_text = @ref.Ref("")
  let failed_val_none = @ref.Ref(false)
  @JniRuntime.completable_on_done(failed, fn(v, err) {
    failed_val_none.val = v is None
    match err {
      Some(ex) => err_text.val = ex.to_string()
      None => ()
    }
  })
  assert_true(failed_val_none.val)
  assert_true(err_text.val.contains("bad-input"))
}

///|
test "completable_await and await_java_future unwrap exceptions and cancel cleanly" {
  if !@JniHarness.on_device() {
    return
  }
  @JniRuntime.prepare_async_thread()
  let ok_text = @ref.Ref("")
  let unwrapped_cls = @ref.Ref("")
  let unwrapped_msg = @ref.Ref("")
  let cancelled_ok = @ref.Ref(false)
  let generic_text = @ref.Ref("")
  @async.run_async_main(async fn() {
    // 1. Threaded CompletableFuture completion via await_java_future -> completable_await.
    let cf = cf_new()
    run_on_java_thread(fn() {
      @JniHarness.sleep_ms(25)
      ignore(cf_complete(cf, @JniRuntime.jstring("awaited-cf").unwrap()))
    })
    match @JniRuntime.await_java_future(cf) {
      Some(o) => ok_text.val = o.as_string()
      None => ()
    }

    // 2. CompletionException unwrapping via completable_await.
    let failed = cf_new()
    let supply_failed = cf_new()
    ignore(
      cf_complete_exceptionally(
        supply_failed,
        new_illegal_arg("unwrapped-boom"),
      ),
    )
    // Calling thenApply on a failed CompletableFuture wraps cause in CompletionException.
    let fn_proxy = @JniRuntime.implement([b"java/util/function/Function"], fn(
      _name,
      args,
    ) {
      match args.get(0) {
        Some(v) => v
        None => None
      }
    })
    let then_apply = @JniRuntime.lookup_member(
      b"java/util/concurrent/CompletableFuture", b"thenApply", b"(Ljava/util/function/Function;)Ljava/util/concurrent/CompletableFuture;",
      false,
    )
    let ta_args = @JniRuntime.Args::make(1)
    ta_args.set_obj(0, fn_proxy)
    let wrapped = then_apply.invoke_obj(supply_failed, ta_args).unwrap()
    @JniRuntime.keepalive(fn_proxy)
    ignore(failed)
    ignore(@JniRuntime.completable_await(wrapped)) catch {
      @JniRuntime.JniError::Exception(_) as jerr => {
        unwrapped_cls.val = jerr.class_name()
        unwrapped_msg.val = jerr.message()
      }
      _ => ()
    }

    // 3. Cancellation cancels underlying CompletableFuture(true).
    let pending = cf_new()
    let timed = @JniRuntime.with_timeout_ms(25, async fn() {
      @JniRuntime.completable_await(pending)
    })
    assert_true(timed is None)
    cancelled_ok.val = cf_is_cancelled(pending)

    // 4. Generic Future fallback (FutureTask is Future, not CompletionStage or ListenableFuture).
    let callable = @JniRuntime.implement([b"java/util/concurrent/Callable"], fn(
      name,
      _args,
    ) {
      if name == "call" {
        @JniRuntime.jstring("future-task-ok")
      } else {
        None
      }
    })
    let ft_ctor = @JniRuntime.lookup_member(
      b"java/util/concurrent/FutureTask", b"<init>", b"(Ljava/util/concurrent/Callable;)V",
      false,
    )
    let ft_args = @JniRuntime.Args::make(1)
    ft_args.set_obj(0, callable)
    let ft = ft_ctor.invoke_new(ft_args).unwrap()
    @JniRuntime.keepalive(callable)
    let ft_run = @JniRuntime.lookup_member(
      b"java/util/concurrent/FutureTask", b"run", b"()V", false,
    )
    run_on_java_thread(fn() {
      @JniHarness.sleep_ms(20)
      ft_run.invoke_void(ft, @JniRuntime.Args::make(0))
    })
    match @JniRuntime.await_java_future(ft) {
      Some(o) => generic_text.val = o.as_string()
      None => ()
    }
  })
  assert_eq(ok_text.val, "awaited-cf")
  assert_eq(unwrapped_cls.val, "java.lang.IllegalArgumentException")
  assert_eq(unwrapped_msg.val, "unwrapped-boom")
  assert_true(cancelled_ok.val)
  assert_eq(generic_text.val, "future-task-ok")
}

///|
test "OutcomeReceiver and await_outcome enforce API 31 guard and deliver result/error" {
  if !@JniHarness.on_device() {
    return
  }
  if !@JniRuntime.api_available(31) {
    let mut unavailable = false
    ignore(@JniRuntime.outcome_receiver(fn(_v) { () }, fn(_e) { () })) catch {
      e => unavailable = e.is_unavailable()
    }
    assert_true(unavailable)
    return
  }

  let m_on_result = @JniRuntime.lookup_member(
    b"android/os/OutcomeReceiver", b"onResult", b"(Ljava/lang/Object;)V", false,
  )
  let m_on_error = @JniRuntime.lookup_member(
    b"android/os/OutcomeReceiver", b"onError", b"(Ljava/lang/Throwable;)V", false,
  )

  let got = @ref.Ref("")
  let rx = @JniRuntime.outcome_receiver(
    fn(v) {
      match v {
        Some(o) => got.val = o.as_string()
        None => ()
      }
    },
    fn(_e) { () },
  )
  let s = @JniRuntime.jstring("outcome-ok").unwrap()
  let r_args = @JniRuntime.Args::make(1)
  r_args.set_obj(0, s)
  m_on_result.invoke_void(rx, r_args)
  @JniRuntime.keepalive(s)
  @JniRuntime.check_jni()
  assert_eq(got.val, "outcome-ok")

  @JniRuntime.prepare_async_thread()
  let awaited_val = @ref.Ref("")
  let awaited_err = @ref.Ref("")
  @async.run_async_main(async fn() {
    let res = @JniRuntime.await_outcome(receiver => {
      run_on_java_thread(fn() {
        @JniHarness.sleep_ms(15)
        let v = @JniRuntime.jstring("async-outcome").unwrap()
        let a = @JniRuntime.Args::make(1)
        a.set_obj(0, v)
        m_on_result.invoke_void(receiver, a)
        @JniRuntime.keepalive(v)
      })
    })
    match res {
      Some(o) => awaited_val.val = o.as_string()
      None => ()
    }

    ignore(
      @JniRuntime.await_outcome(receiver => {
        let ex = new_illegal_arg("outcome-boom")
        let a = @JniRuntime.Args::make(1)
        a.set_obj(0, ex)
        m_on_error.invoke_void(receiver, a)
        @JniRuntime.keepalive(ex)
      }),
    ) catch {
      @JniRuntime.JniError::Exception(_) as jerr =>
        awaited_err.val = jerr.message()
      _ => ()
    }
  })
  assert_eq(awaited_val.val, "async-outcome")
  assert_eq(awaited_err.val, "outcome-boom")
}

///|
test "ParcelFileDescriptor get, detach, adopt, and close round-trip via createPipe" {
  if !@JniHarness.on_device() {
    return
  }
  let create_pipe = @JniRuntime.lookup_member(
    b"android/os/ParcelFileDescriptor", b"createPipe", b"()[Landroid/os/ParcelFileDescriptor;",
    true,
  )
  let pair = match create_pipe.invoke_static_obj(@JniRuntime.Args::make(0)) {
    Some(arr) => arr
    None => {
      @JniRuntime.check_jni()
      assert_true(false)
      return
    }
  }
  let arr_get = @JniRuntime.lookup_member(
    b"java/lang/reflect/Array", b"get", b"(Ljava/lang/Object;I)Ljava/lang/Object;",
    true,
  )
  let a0 = @JniRuntime.Args::make(2)
  a0.set_obj(0, pair)
  a0.set_i32(1, 0)
  let read_pfd = arr_get.invoke_static_obj(a0).unwrap()
  let a1 = @JniRuntime.Args::make(2)
  a1.set_obj(0, pair)
  a1.set_i32(1, 1)
  let write_pfd = arr_get.invoke_static_obj(a1).unwrap()
  @JniRuntime.keepalive(pair)

  let fd_before = @JniRuntime.parcel_fd_get(read_pfd)
  assert_true(fd_before >= 0)
  assert_true(@JniRuntime.parcel_fd_get(write_pfd) >= 0)

  let detached = @JniRuntime.parcel_fd_detach(read_pfd)
  assert_eq(detached, fd_before)

  let mut detached_err = false
  ignore(@JniRuntime.parcel_fd_get(read_pfd)) catch {
    _ => detached_err = true
  }
  assert_true(detached_err)

  let adopted = @JniRuntime.parcel_fd_adopt(detached)
  assert_eq(@JniRuntime.parcel_fd_get(adopted), detached)
  @JniRuntime.parcel_fd_close(adopted)
  @JniRuntime.parcel_fd_close(write_pfd)
}

///|
test "flow_collect and flow_to_queue work when kotlinx.coroutines.flow is present" {
  if !@JniHarness.on_device() {
    return
  }
  if !@JniRuntime.member_available(
      b"kotlinx/coroutines/flow/Flow", b"collect", b"(Lkotlinx/coroutines/flow/FlowCollector;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
      false,
    ) {
    let mut unavailable = false
    ignore(@JniRuntime.flow_collect(@JniRuntime.null_object(), fn(_v) { () })) catch {
      e => unavailable = e.is_unavailable()
    }
    assert_true(unavailable)
    return
  }

  let emit_m = @JniRuntime.lookup_member(
    b"kotlinx/coroutines/flow/FlowCollector", b"emit", b"(Ljava/lang/Object;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
    false,
  )
  let unit_field = @JniRuntime.FieldCell::make(
    b"kotlin/Unit", b"INSTANCE", b"Lkotlin/Unit;", true,
  )
  let unit = unit_field.get_static_obj().unwrap()
  let make_flow = fn(items : Array[String]) -> @JniRuntime.JObject raise {
    @JniRuntime.implement([b"kotlinx/coroutines/flow/Flow"], (name, args) => {
      if name == "collect" {
        match (args.get(0), args.get(1)) {
          (Some(Some(collector)), Some(Some(cont))) => {
            for item in items {
              let js = @JniRuntime.jstring(item).unwrap()
              let ea = @JniRuntime.Args::make(2)
              ea.set_obj(0, js)
              ea.set_obj(1, cont)
              ignore(emit_m.invoke_obj(collector, ea))
              @JniRuntime.keepalive(js)
              @JniRuntime.keepalive(cont)
              @JniRuntime.check_jni()
            }
            Some(unit)
          }
          _ => Some(unit)
        }
      } else {
        None
      }
    })
  }

  let collected : Array[String] = []
  let completed = @ref.Ref(false)
  let flow = make_flow(["one", "two", "three"])
  let sub = @JniRuntime.flow_collect(
    flow,
    fn(item) {
      match item {
        Some(o) => collected.push(o.as_string())
        None => ()
      }
    },
    on_complete=fn() { completed.val = true },
  )
  let mut spins = 0
  while !completed.val && spins < 100 {
    @JniHarness.sleep_ms(10)
    spins = spins + 1
  }
  assert_true(completed.val)
  assert_eq(collected, ["one", "two", "three"])
  assert_true(!sub.is_active())

  let (q, qsub) = @JniRuntime.flow_to_queue(make_flow(["a", "b"]), capacity=8)
  @JniRuntime.prepare_async_thread()
  let q_items : Array[String] = []
  @async.run_async_main(async fn() {
    while true {
      let next = q.get() catch { _ => break }
      match next {
        Some(o) => q_items.push(o.as_string())
        None => ()
      }
    }
  })
  qsub.cancel()
  assert_eq(q_items, ["a", "b"])
}
