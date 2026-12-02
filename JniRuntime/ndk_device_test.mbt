///|
/// port-status: smoke
test "NDK AChoreographer post_vsync_frame and on_vsync_frames deliver monotonic timestamps" {
  if !@JniHarness.on_device() {
    return
  }
  let one_shot_ts = @ref.Ref(0L)
  let loop_count = @ref.Ref(0)
  let loop_last_ts = @ref.Ref(0L)
  let loop_monotonic = @ref.Ref(true)
  let sub_slot : @ref.Ref[@JniRuntime.Subscription?] = @ref.Ref(None)
  @JniRuntime.dispatch_main(fn() {
    @JniRuntime.post_vsync_frame(fn(ts) { one_shot_ts.val = ts }) catch {
      _ => ()
    }
    let sub = @JniRuntime.on_vsync_frames(fn(ts) {
      if loop_last_ts.val > 0L && ts < loop_last_ts.val {
        loop_monotonic.val = false
      }
      loop_last_ts.val = ts
      loop_count.val = loop_count.val + 1
      loop_count.val < 3
    }) catch {
      _ => @JniRuntime.Subscription::empty()
    }
    sub_slot.val = Some(sub)
  })
  let mut spins = 0
  while (one_shot_ts.val == 0L || loop_count.val < 3) && spins < 100 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  match sub_slot.val {
    Some(s) => s.cancel()
    None => ()
  }
  assert_true(one_shot_ts.val > 0L)
  assert_true(loop_count.val >= 3)
  assert_true(loop_monotonic.val)
}

///|
/// port-status: smoke
test "NDK AndroidBitmap info, write_pixels, read_pixels, and blit_to_direct_buffer roundtrip" {
  if !@JniHarness.on_device() {
    return
  }
  let cfg_field = @JniRuntime.FieldCell::make(
    b"android/graphics/Bitmap$Config", b"ARGB_8888", b"Landroid/graphics/Bitmap$Config;",
    true,
  )
  let cfg = match cfg_field.get_static_obj() {
    Some(c) => c
    None => fail("Bitmap.Config.ARGB_8888 missing")
  }
  let create_m = @JniRuntime.MemberCell::make(
    b"android/graphics/Bitmap", b"createBitmap", b"(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;",
    true,
  )
  let args = @JniRuntime.Args::make(3)
  args.set_i32(0, 4)
  args.set_i32(1, 4)
  args.set_obj(2, cfg)
  let bmp = match create_m.invoke_static_obj(args) {
    Some(b) => b
    None => fail("Bitmap.createBitmap returned null")
  }
  defer @JniRuntime.keepalive(cfg)
  defer @JniRuntime.keepalive(bmp)

  let info = @JniRuntime.bitmap_info(bmp)
  assert_eq(info.width, 4)
  assert_eq(info.height, 4)
  assert_eq(info.stride, 16)
  assert_eq(info.format, 1)

  let src_arr : FixedArray[Byte] = FixedArray::makei(64, fn(i) {
    ((i * 7 + 3) & 0xFF).to_byte()
  })
  let src = Bytes::from_array(src_arr[:])
  let w_info = @JniRuntime.bitmap_write_pixels(bmp, src[:])
  assert_eq(w_info, info)

  let dst : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  let r_info = @JniRuntime.bitmap_read_pixels(bmp, dst)
  assert_eq(r_info, info)
  for i = 0; i < 64; i = i + 1 {
    assert_eq(dst[i], src[i])
  }

  let dbuf = match @JniRuntime.DirectBuffer::alloc(64) {
    Some(d) => d
    None => fail("DirectBuffer::alloc failed")
  }
  let b_info = @JniRuntime.bitmap_blit_to_direct_buffer(bmp, dbuf)
  assert_eq(b_info, info)
  match dbuf.to_bytes() {
    Some(blitted) => assert_eq(blitted, src)
    None => fail("DirectBuffer::to_bytes failed")
  }
}

///|
/// port-status: smoke
test "NDK AHardwareBuffer alloc, read/write, Java roundtrip, and close" {
  if !@JniHarness.on_device() {
    return
  }
  // FORMAT_BLOB = 0x21, USAGE_CPU_READ_OFTEN | USAGE_CPU_WRITE_OFTEN = 0x33
  let hb = @JniRuntime.HardwareBuffer::alloc(64, 1, 0x21, 0x33UL)
  defer hb.close()
  assert_true(!hb.is_closed())
  assert_true(hb.raw_ptr() != 0UL)
  let desc = hb.describe()
  assert_eq(desc.width, 64)
  assert_eq(desc.height, 1)
  assert_eq(desc.layers, 1)
  assert_eq(desc.format, 0x21)

  let payload = Bytes::from_array(
    FixedArray::makei(64, fn(i) { ((i * 5 + 11) & 0xFF).to_byte() })[:],
  )
  assert_eq(hb.write_bytes(payload[:]), 64)
  let read_back : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  assert_eq(hb.read_bytes(read_back), 64)
  for i = 0; i < 64; i = i + 1 {
    assert_eq(read_back[i], payload[i])
  }

  let j_hb = hb.to_java()
  let hb2 = @JniRuntime.HardwareBuffer::from_java(j_hb)
  defer hb2.close()
  let read_back2 : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  assert_eq(hb2.read_bytes(read_back2), 64)
  for i = 0; i < 64; i = i + 1 {
    assert_eq(read_back2[i], payload[i])
  }
  hb2.close()
  hb2.close()
  assert_true(hb2.is_closed())
  assert_eq(hb2.raw_ptr(), 0UL)
}

///|
/// port-status: smoke
test "NDK ASharedMemory create, size, set_prot, and ASensorManager query" {
  if !@JniHarness.on_device() {
    return
  }
  let fd = @JniRuntime.shared_memory_create("mbt_ndk_shm_test", 4096)
  assert_true(fd >= 0)
  assert_eq(@JniRuntime.shared_memory_size(fd), 4096L)
  // PROT_READ = 1
  assert_true(@JniRuntime.shared_memory_set_prot(fd, 1))
  // Adopt & close fd via ParcelFileDescriptor so no fd leaks
  let adopt_m = @JniRuntime.MemberCell::make(
    b"android/os/ParcelFileDescriptor", b"adoptFd", b"(I)Landroid/os/ParcelFileDescriptor;",
    true,
  )
  let args = @JniRuntime.Args::make(1)
  args.set_i32(0, fd)
  match adopt_m.invoke_static_obj(args) {
    Some(pfd) => {
      let close_m = @JniRuntime.MemberCell::make(
        b"android/os/ParcelFileDescriptor", b"close", b"()V", false,
      )
      close_m.invoke_void(pfd, @JniRuntime.Args::make(0))
      @JniRuntime.keepalive(pfd)
    }
    None => ()
  }

  if @JniRuntime.sensor_available(@JniRuntime.SENSOR_TYPE_ACCELEROMETER) {
    let stream = @JniRuntime.SensorStream::open(
      @JniRuntime.SENSOR_TYPE_ACCELEROMETER,
      sampling_period_us=20000,
    )
    defer stream.close()
    assert_true(!stream.is_closed())
    ignore(stream.poll_events(max_events=8))
    stream.close()
    stream.close()
    assert_true(stream.is_closed())
  }
}

///|
/// port-status: smoke
test "NDK await_vsync_frame, looper_watch_fd, and AAudioInputStream handle lifecycle cleanly" {
  if !@JniHarness.on_device() {
    return
  }

  // 1. await_vsync_frame coroutine suspension on main Choreographer
  @JniRuntime.prepare_async_thread()
  let vsync_ts = @ref.Ref(0L)
  @async.run_async_main(async fn() {
    vsync_ts.val = @JniRuntime.await_vsync_frame()
  })
  assert_true(vsync_ts.val > 0L)

  // 2. ALooper FD watch via ParcelFileDescriptor.createPipe()
  let create_pipe = @JniRuntime.lookup_member(
    b"android/os/ParcelFileDescriptor", b"createPipe", b"()[Landroid/os/ParcelFileDescriptor;",
    true,
  )
  let pair = create_pipe.invoke_static_obj(@JniRuntime.Args::make(0)).unwrap()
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

  let rfd = @JniRuntime.parcel_fd_get(read_pfd)
  let fd_fired = @ref.Ref(false)
  let sub_slot : @ref.Ref[@JniRuntime.Subscription?] = @ref.Ref(None)
  let armed = @ref.Ref(false)
  @JniRuntime.dispatch_main(fn() {
    let sub = @JniRuntime.looper_watch_fd(
      rfd,
      @JniRuntime.ALOOPER_EVENT_INPUT,
      fn(_fd, ev) {
        if (ev & @JniRuntime.ALOOPER_EVENT_INPUT) != 0 {
          fd_fired.val = true
        }
        false
      },
    ) catch {
      _ => @JniRuntime.Subscription::empty()
    }
    sub_slot.val = Some(sub)
    armed.val = true
  })
  let mut arm_spins = 0
  while !armed.val && arm_spins < 100 {
    @JniHarness.sleep_ms(10)
    arm_spins = arm_spins + 1
  }
  assert_true(armed.val)

  // Write 1 byte via ParcelFileDescriptor.AutoCloseOutputStream to wake ALooper.
  let os_ctor = @JniRuntime.lookup_member(
    b"android/os/ParcelFileDescriptor$AutoCloseOutputStream", b"<init>", b"(Landroid/os/ParcelFileDescriptor;)V",
    false,
  )
  let os_args = @JniRuntime.Args::make(1)
  os_args.set_obj(0, write_pfd)
  let out_stream = os_ctor.invoke_new(os_args).unwrap()
  @JniRuntime.keepalive(write_pfd)
  let write_m = @JniRuntime.lookup_member(
    b"java/io/OutputStream", b"write", b"(I)V", false,
  )
  let wa = @JniRuntime.Args::make(1)
  wa.set_i32(0, 65)
  write_m.invoke_void(out_stream, wa)
  let close_os = @JniRuntime.lookup_member(
    b"java/io/OutputStream", b"close", b"()V", false,
  )
  close_os.invoke_void(out_stream, @JniRuntime.Args::make(0))

  let mut fd_spins = 0
  while !fd_fired.val && fd_spins < 100 {
    @JniHarness.sleep_ms(10)
    fd_spins = fd_spins + 1
  }
  match sub_slot.val {
    Some(s) => s.cancel()
    None => ()
  }
  @JniRuntime.parcel_fd_close(read_pfd)
  assert_true(fd_fired.val)

  // 3. AAudioInputStream opens/closes cleanly or raises JniError cleanly when RECORD_AUDIO is absent.
  let open_res = Some(
    @JniRuntime.AAudioInputStream::open(
      sample_rate=48000,
      channels=1,
      ring_capacity_frames=4096,
      low_latency=false,
    ),
  ) catch {
    _ => None
  }
  match open_res {
    Some(mic) => {
      assert_true(mic.sample_rate() > 0)
      assert_eq(mic.channels(), 1)
      mic.close()
      mic.close()
      assert_true(mic.is_closed())
    }
    None => ()
  }
  @JniRuntime.check_jni()
}
