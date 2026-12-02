///|
fn assert_unavailable(err : Error) -> Unit raise {
  match err {
    @JniRuntime.JniError::Exception(_) as jerr => {
      assert_true(jerr.is_unavailable())
      assert_true(!jerr.is_timeout())
      assert_true(!jerr.is_cancelled())
      assert_eq(jerr.domain(), "jni")
      assert_eq(jerr.message(), "unavailable")
    }
    _ => assert_true(false, msg="expected JniError unavailable, got \{err}")
  }
}

///|
test "sync Android async bridges and ParcelFD raise unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()

  let mut hit = false
  @JniRuntime.completable_on_done(obj, fn(_v, _e) { () }) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.outcome_receiver(fn(_v) { () }, fn(_e) { () })) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(
    @JniRuntime.flow_collect(obj, fn(_item) { () }, on_error=fn(_err) { () }, on_complete=fn() {
      ()
    }),
  ) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.flow_collect(obj, fn(_item) { () })) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.flow_to_queue(obj)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.flow_to_queue(obj, capacity=0)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.parcel_fd_detach(obj)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.parcel_fd_get(obj)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.parcel_fd_adopt(3)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.parcel_fd_adopt(-1)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  @JniRuntime.parcel_fd_close(obj) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)
}

///|
async test "async Android bridges raise unavailable on host without invoking start" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()

  let mut hit = false
  ignore(@JniRuntime.completable_await(obj)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  ignore(@JniRuntime.await_java_future(obj)) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)

  hit = false
  let start_called = @ref.Ref(false)
  ignore(@JniRuntime.await_outcome(fn(_rx) { start_called.val = true })) catch {
    e => {
      assert_unavailable(e)
      hit = true
    }
  }
  assert_true(hit)
  assert_true(!start_called.val)
}

///|
test "public signatures of future_get and Android async bridges typecheck" {
  let _fg : (@JniRuntime.JObject, Int64) -> @JniRuntime.JObject? raise @JniRuntime.JniError = @JniRuntime.future_get
  let _cod : (
    @JniRuntime.JObject,
    (@JniRuntime.JObject?, @JniRuntime.JObject?) -> Unit,
  ) -> Unit raise @JniRuntime.JniError = @JniRuntime.completable_on_done
  let _ca : async (@JniRuntime.JObject) -> @JniRuntime.JObject? = @JniRuntime.completable_await
  let _ajf : async (@JniRuntime.JObject) -> @JniRuntime.JObject? = @JniRuntime.await_java_future
  let _orx : ((@JniRuntime.JObject?) -> Unit, (@JniRuntime.JObject) -> Unit) -> @JniRuntime.JObject raise @JniRuntime.JniError = @JniRuntime.outcome_receiver
  let _ao : async ((@JniRuntime.JObject) -> Unit raise) -> @JniRuntime.JObject? = @JniRuntime.await_outcome
  let _pfd_detach : (@JniRuntime.JObject) -> Int32 raise @JniRuntime.JniError = @JniRuntime.parcel_fd_detach
  let _pfd_get : (@JniRuntime.JObject) -> Int32 raise @JniRuntime.JniError = @JniRuntime.parcel_fd_get
  let _pfd_adopt : (Int32) -> @JniRuntime.JObject raise @JniRuntime.JniError = @JniRuntime.parcel_fd_adopt
  let _pfd_close : (@JniRuntime.JObject) -> Unit raise @JniRuntime.JniError = @JniRuntime.parcel_fd_close
  ignore(
    (
      _fg, _cod, _ca, _ajf, _orx, _ao, _pfd_detach, _pfd_get, _pfd_adopt, _pfd_close,
    ),
  )
}
