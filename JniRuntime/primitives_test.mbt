///|
suberror PrimHostTestErr {
  Custom
}

///|
test "REF_TYPE constants match JNI jobjectRefType values" {
  assert_eq(@JniRuntime.REF_TYPE_INVALID, 0)
  assert_eq(@JniRuntime.REF_TYPE_LOCAL, 1)
  assert_eq(@JniRuntime.REF_TYPE_GLOBAL, 2)
  assert_eq(@JniRuntime.REF_TYPE_WEAK_GLOBAL, 3)
}

///|
test "with_monitor and ensure_local_capacity raise unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()
  let non_raising : () -> Int32 = fn() { 42 }
  let mut monitor_unavail = false
  ignore(@JniRuntime.with_monitor(obj, non_raising)) catch {
    @JniRuntime.JniError::Exception(_) as e => {
      monitor_unavail = e.is_unavailable()
      assert_eq(e.domain(), "jni")
      assert_eq(e.message(), "unavailable")
    }
    _ => ()
  }
  assert_true(monitor_unavail)

  let mut monitor_raising_unavail = false
  ignore(
    @JniRuntime.with_monitor(obj, fn() -> Int32 raise {
      raise PrimHostTestErr::Custom
    }),
  ) catch {
    @JniRuntime.JniError::Exception(_) as e =>
      monitor_raising_unavail = e.is_unavailable()
    _ => ()
  }
  assert_true(monitor_raising_unavail)

  let mut cap_unavail = false
  @JniRuntime.ensure_local_capacity(64) catch {
    e => cap_unavail = e.is_unavailable()
  }
  assert_true(cap_unavail)
}

///|
test "JLocal and local-returning primitives behave safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()
  let args = @JniRuntime.Args::make(0)
  let mid = @JniRuntime.from_reflected_method(obj)
  let field_cell = @JniRuntime.FieldCell::make(
    b"java/lang/System", b"out", b"Ljava/io/PrintStream;", true,
  )

  let loc_from = @JniRuntime.JLocal::from_jobject(obj)
  assert_true(loc_from.is_null())
  loc_from.delete()

  let loc_call = @JniRuntime.call_local(obj, mid, args)
  assert_true(loc_call.is_null())
  loc_call.delete()

  let loc_static = @JniRuntime.call_static_local(obj, mid, args)
  assert_true(loc_static.is_null())
  loc_static.delete()

  let loc_new = @JniRuntime.new_object_local(obj, mid, args)
  assert_true(loc_new.is_null())
  loc_new.delete()

  let loc_field = @JniRuntime.field_get_local(field_cell, obj)
  assert_true(loc_field.is_null())
  loc_field.delete()

  let loc_static_field = @JniRuntime.field_get_static_local(field_cell)
  assert_true(loc_static_field.is_null())
  loc_static_field.delete()
}

///|
test "reflection, hierarchy, alloc, throw and dex primitives behave safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()
  assert_eq(@JniRuntime.object_ref_type(obj), @JniRuntime.REF_TYPE_INVALID)
  assert_true(@JniRuntime.get_superclass(obj) is None)
  assert_true(!@JniRuntime.is_assignable_from(obj, obj))
  assert_true(!@JniRuntime.is_instance_of_class(obj, obj))

  let mut alloc_unavail = false
  ignore(@JniRuntime.alloc_object(obj)) catch {
    e => alloc_unavail = e.is_unavailable()
  }
  assert_true(alloc_unavail)

  let mid = @JniRuntime.from_reflected_method(obj)
  assert_true(@JniRuntime.to_reflected_method(obj, mid, false) is None)
  assert_true(@JniRuntime.to_reflected_method(obj, mid, true) is None)

  let fid = @JniRuntime.from_reflected_field(obj)
  assert_true(@JniRuntime.to_reflected_field(obj, fid, false) is None)
  assert_true(@JniRuntime.to_reflected_field(obj, fid, true) is None)

  @JniRuntime.throw_new(b"java/lang/IllegalArgumentException", "bad arg 你好")
  @JniRuntime.rethrow(obj)

  let mut dex_unavail = false
  ignore(@JniRuntime.load_dex_bytes(b"dex\n035\x00"[:])) catch {
    e => dex_unavail = e.is_unavailable()
  }
  assert_true(dex_unavail)

  let mut dex_parent_unavail = false
  ignore(@JniRuntime.load_dex_bytes(b"dex"[:], parent_loader=obj)) catch {
    e => dex_parent_unavail = e.is_unavailable()
  }
  assert_true(dex_parent_unavail)

  let mut load_cls_unavail = false
  ignore(@JniRuntime.load_dex_class(obj, "java.lang.String")) catch {
    e => load_cls_unavail = e.is_unavailable()
  }
  assert_true(load_cls_unavail)
}
