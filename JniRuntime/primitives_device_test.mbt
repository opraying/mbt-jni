///|
suberror PrimDeviceErr {
  ExpectedBoom
}

///|
test "device: with_monitor supports normal, reentrant, and raising scopes" {
  if !@JniHarness.on_device() {
    return
  }
  let lock = match @JniRuntime.jstring("monitor-lock") {
    Some(v) => v
    None => {
      assert_true(false)
      return
    }
  }
  let direct = @JniRuntime.with_monitor(lock, fn() { 42 }) catch { _ => -1 }
  assert_eq(direct, 42)

  let nested = @JniRuntime.with_monitor(lock, () => {
    @JniRuntime.with_monitor(lock, () => 99)
  }) catch {
    _ => -1
  }
  assert_eq(nested, 99)

  let mut caught = false
  ignore(
    @JniRuntime.with_monitor(lock, fn() -> Int32 raise {
      raise PrimDeviceErr::ExpectedBoom
    }),
  ) catch {
    PrimDeviceErr::ExpectedBoom => caught = true
    _ => ()
  }
  assert_true(caught)

  // Monitor must have been exited on unwind so re-entering succeeds cleanly.
  let after = @JniRuntime.with_monitor(lock, fn() { 7 }) catch { _ => -1 }
  assert_eq(after, 7)
}

///|
test "device: ensure_local_capacity and JLocal API avoid global ref growth" {
  if !@JniHarness.on_device() {
    return
  }
  let str_cls = match @JniRuntime.cached_class(b"java/lang/String") {
    Some(c) => c
    None => {
      assert_true(false)
      return
    }
  }
  let sb_cls = match @JniRuntime.cached_class(b"java/lang/StringBuilder") {
    Some(c) => c
    None => {
      assert_true(false)
      return
    }
  }
  let pair_cls = match @JniRuntime.cached_class(b"android/util/Pair") {
    Some(c) => c
    None => {
      assert_true(false)
      return
    }
  }
  let value_of_mid = @JniRuntime.get_static_method(
    str_cls, b"valueOf\x00", b"(I)Ljava/lang/String;\x00",
  )
  let to_upper_mid = @JniRuntime.get_method(
    str_cls, b"toUpperCase\x00", b"()Ljava/lang/String;\x00",
  )
  let sb_init_mid = @JniRuntime.get_method(
    sb_cls, b"<init>\x00", b"(Ljava/lang/String;)V\x00",
  )
  let pair_init_mid = @JniRuntime.get_method(
    pair_cls, b"<init>\x00", b"(Ljava/lang/Object;Ljava/lang/Object;)V\x00",
  )
  let pair_first_cell = @JniRuntime.FieldCell::make(
    b"android/util/Pair", b"first", b"Ljava/lang/Object;", false,
  )
  let system_out_cell = @JniRuntime.FieldCell::make(
    b"java/lang/System", b"out", b"Ljava/io/PrintStream;", true,
  )

  let seed = @JniRuntime.jstring("hello").unwrap()
  let pair_args = @JniRuntime.Args::make(2)
  pair_args.set_obj(0, seed)
  pair_args.set_obj(1, seed)
  let pair_obj = @JniRuntime.new_object(pair_cls, pair_init_mid, pair_args).unwrap()
  @JniRuntime.keepalive(seed)

  // Warm FieldCells before measuring live_globals().
  ignore(pair_first_cell.get_obj(pair_obj))
  ignore(system_out_cell.get_static_obj())
  let before_globals = @JniRuntime.live_globals()

  let promoted_upper = @JniRuntime.with_local_frame(64, () => {
    @JniRuntime.ensure_local_capacity(64)

    let from_global = @JniRuntime.JLocal::from_jobject(seed)
    assert_true(!from_global.is_null())
    from_global.delete()

    let static_args = @JniRuntime.Args::make(1)
    static_args.set_i32(0, 123)
    let local_num = @JniRuntime.call_static_local(
      str_cls, value_of_mid, static_args,
    )
    assert_true(!local_num.is_null())
    local_num.delete()

    let local_upper = @JniRuntime.call_local(
      seed,
      to_upper_mid,
      @JniRuntime.Args::make(0),
    )
    assert_true(!local_upper.is_null())

    let sb_args = @JniRuntime.Args::make(1)
    sb_args.set_obj(0, seed)
    let local_sb = @JniRuntime.new_object_local(sb_cls, sb_init_mid, sb_args)
    @JniRuntime.keepalive(seed)
    assert_true(!local_sb.is_null())
    local_sb.delete()

    let local_first = @JniRuntime.field_get_local(pair_first_cell, pair_obj)
    assert_true(!local_first.is_null())
    local_first.delete()

    let local_out = @JniRuntime.field_get_static_local(system_out_cell)
    assert_true(!local_out.is_null())
    local_out.delete()

    local_upper.promote()
  }) catch {
    _ => None
  }

  match promoted_upper {
    Some(up) => {
      assert_eq(up.as_string(), "HELLO")
      @JniRuntime.keepalive(up)
    }
    None => assert_true(false)
  }
  // Only at most one promoted object (now droppable) was created; zero extra leaked globals.
  assert_true(@JniRuntime.live_globals() <= before_globals + 1)
}

///|
test "device: reflection, hierarchy, ref type and alloc_object work cleanly" {
  if !@JniHarness.on_device() {
    return
  }
  let obj_cls = @JniRuntime.cached_class(b"java/lang/Object").unwrap()
  let str_cls = @JniRuntime.cached_class(b"java/lang/String").unwrap()
  let cs_cls = @JniRuntime.cached_class(b"java/lang/CharSequence").unwrap()
  let int_cls = @JniRuntime.cached_class(b"java/lang/Integer").unwrap()
  let sb_cls = @JniRuntime.cached_class(b"java/lang/StringBuilder").unwrap()
  let sys_cls = @JniRuntime.cached_class(b"java/lang/System").unwrap()

  let s = @JniRuntime.jstring("abc").unwrap()
  assert_eq(@JniRuntime.object_ref_type(s), @JniRuntime.REF_TYPE_GLOBAL)

  match @JniRuntime.get_superclass(str_cls) {
    Some(sup) => assert_eq(sup, obj_cls)
    None => assert_true(false)
  }
  assert_true(@JniRuntime.get_superclass(obj_cls) is None)

  assert_true(@JniRuntime.is_assignable_from(str_cls, obj_cls))
  assert_true(@JniRuntime.is_assignable_from(str_cls, cs_cls))
  assert_true(!@JniRuntime.is_assignable_from(obj_cls, str_cls))

  assert_true(@JniRuntime.is_instance_of_class(s, str_cls))
  assert_true(@JniRuntime.is_instance_of_class(s, obj_cls))
  assert_true(!@JniRuntime.is_instance_of_class(s, int_cls))

  let raw_sb = @JniRuntime.alloc_object(sb_cls) catch { _ => None }
  match raw_sb {
    Some(inst) => assert_true(@JniRuntime.is_instance_of_class(inst, sb_cls))
    None => assert_true(false)
  }

  let mut iface_threw = false
  ignore(@JniRuntime.alloc_object(cs_cls)) catch {
    e => iface_threw = e.is_instance(b"java/lang/InstantiationException")
  }
  assert_true(iface_threw)

  // Method reflection round-trip (instance + static).
  let len_mid = @JniRuntime.get_method(str_cls, b"length\x00", b"()I\x00")
  let len_m_obj = @JniRuntime.to_reflected_method(str_cls, len_mid, false).unwrap()
  let len_mid_rt = @JniRuntime.from_reflected_method(len_m_obj)
  assert_eq(@JniRuntime.call_i32(s, len_mid_rt, @JniRuntime.Args::make(0)), 3)

  let val_mid = @JniRuntime.get_static_method(
    str_cls, b"valueOf\x00", b"(I)Ljava/lang/String;\x00",
  )
  let val_m_obj = @JniRuntime.to_reflected_method(str_cls, val_mid, true).unwrap()
  let val_mid_rt = @JniRuntime.from_reflected_method(val_m_obj)
  let vargs = @JniRuntime.Args::make(1)
  vargs.set_i32(0, 77)
  let vres = @JniRuntime.call_static_obj(str_cls, val_mid_rt, vargs).unwrap()
  assert_eq(vres.as_string(), "77")

  // Field reflection round-trip (static System.out).
  let out_cell = @JniRuntime.FieldCell::make(
    b"java/lang/System", b"out", b"Ljava/io/PrintStream;", true,
  )
  ignore(out_cell.get_static_obj())
  let out_f_obj = @JniRuntime.to_reflected_field(sys_cls, out_cell.fid, true).unwrap()
  let out_fid_rt = @JniRuntime.from_reflected_field(out_f_obj)
  let out_f_obj2 = @JniRuntime.to_reflected_field(sys_cls, out_fid_rt, true).unwrap()
  assert_true(out_f_obj2.to_string().contains("out"))
}

///|
test "device: throw_new and rethrow stash UTF-16 exceptions for check_jni" {
  if !@JniHarness.on_device() {
    return
  }
  @JniRuntime.throw_new(b"java/lang/IllegalArgumentException", "bad arg 你好")
  let mut captured : @JniRuntime.JObject? = None
  @JniRuntime.check_jni() catch {
    @JniRuntime.JniError::Exception(ex) as e => {
      assert_true(e.is_instance(b"java/lang/IllegalArgumentException"))
      assert_eq(e.message(), "bad arg 你好")
      captured = Some(ex)
    }
    _ => assert_true(false)
  }
  match captured {
    None => assert_true(false)
    Some(orig) => {
      @JniRuntime.rethrow(orig)
      let mut same = false
      @JniRuntime.check_jni() catch {
        @JniRuntime.JniError::Exception(ex2) => same = ex2 == orig
        _ => ()
      }
      assert_true(same)
    }
  }
}

///|
test "device: load_dex_bytes validates DEX and load_dex_class loads classes" {
  if !@JniHarness.on_device() {
    return
  }
  // Invalid DEX bytes must raise a Java exception cleanly without crashing.
  let mut dex_rejected = false
  ignore(@JniRuntime.load_dex_bytes(b"not-a-valid-dex"[:])) catch {
    @JniRuntime.JniError::Exception(_) => dex_rejected = true
    _ => ()
  }
  assert_true(dex_rejected)

  // Verify load_dex_class with the system ClassLoader.
  let cl_cls = @JniRuntime.cached_class(b"java/lang/ClassLoader").unwrap()
  let get_sys = @JniRuntime.get_static_method(
    cl_cls, b"getSystemClassLoader\x00", b"()Ljava/lang/ClassLoader;\x00",
  )
  let sys_loader = @JniRuntime.call_static_obj(
    cl_cls,
    get_sys,
    @JniRuntime.Args::make(0),
  ).unwrap()

  let loaded = @JniRuntime.load_dex_class(sys_loader, "java.lang.String") catch {
    _ => {
      assert_true(false)
      return
    }
  }
  let str_cls = @JniRuntime.cached_class(b"java/lang/String").unwrap()
  assert_eq(loaded, str_cls)

  let mut missing_cls_threw = false
  ignore(
    @JniRuntime.load_dex_class(sys_loader, "com.nonexistent.MbtMissingClass"),
  ) catch {
    e => missing_cls_threw = e.is_instance(b"java/lang/ClassNotFoundException")
  }
  assert_true(missing_cls_threw)
}
