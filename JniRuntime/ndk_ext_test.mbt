///|
test "NDK §6 value types support Eq, Show, Debug and constants match Android NDK" {
  let b1 : @JniRuntime.BitmapInfo = {
    width: 640,
    height: 480,
    stride: 2560,
    format: 1,
    flags: 0,
  }
  let b2 : @JniRuntime.BitmapInfo = {
    width: 640,
    height: 480,
    stride: 2560,
    format: 1,
    flags: 0,
  }
  let b3 : @JniRuntime.BitmapInfo = {
    width: 320,
    height: 240,
    stride: 1280,
    format: 4,
    flags: 1,
  }
  assert_eq(b1, b2)
  assert_true(b1 != b3)
  assert_true(b1.to_string().contains("640"))
  assert_true(b1.to_string().contains("2560"))
  assert_true(b1.to_repr().to_string().contains("BitmapInfo"))

  let d1 : @JniRuntime.HardwareBufferDesc = {
    width: 128,
    height: 64,
    layers: 1,
    format: 1,
    usage: 0x33UL,
    stride: 128,
  }
  let d2 : @JniRuntime.HardwareBufferDesc = {
    width: 128,
    height: 64,
    layers: 1,
    format: 1,
    usage: 0x33UL,
    stride: 128,
  }
  let d3 : @JniRuntime.HardwareBufferDesc = {
    width: 64,
    height: 1,
    layers: 1,
    format: 0x21,
    usage: 0x33UL,
    stride: 64,
  }
  assert_eq(d1, d2)
  assert_true(d1 != d3)
  assert_true(d1.to_string().contains("128"))
  assert_true(d1.to_repr().to_string().contains("HardwareBufferDesc"))

  let s1 : @JniRuntime.SensorEventSample = {
    sensor_type: @JniRuntime.SENSOR_TYPE_ACCELEROMETER,
    timestamp_ns: 123456789L,
    accuracy: 3,
    x: 0.1,
    y: 9.8,
    z: -0.2,
    w: 0.0,
  }
  let s2 : @JniRuntime.SensorEventSample = {
    sensor_type: @JniRuntime.SENSOR_TYPE_ACCELEROMETER,
    timestamp_ns: 123456789L,
    accuracy: 3,
    x: 0.1,
    y: 9.8,
    z: -0.2,
    w: 0.0,
  }
  let s3 : @JniRuntime.SensorEventSample = {
    sensor_type: @JniRuntime.SENSOR_TYPE_HEART_RATE,
    timestamp_ns: 200L,
    accuracy: 2,
    x: 72.0,
    y: 0.0,
    z: 0.0,
    w: 0.0,
  }
  assert_eq(s1, s2)
  assert_true(s1 != s3)
  assert_true(s1.to_string().contains("123456789"))
  assert_true(s1.to_repr().to_string().contains("SensorEventSample"))

  assert_eq(@JniRuntime.SENSOR_TYPE_ACCELEROMETER, 1)
  assert_eq(@JniRuntime.SENSOR_TYPE_MAGNETIC_FIELD, 2)
  assert_eq(@JniRuntime.SENSOR_TYPE_GYROSCOPE, 4)
  assert_eq(@JniRuntime.SENSOR_TYPE_LIGHT, 5)
  assert_eq(@JniRuntime.SENSOR_TYPE_PROXIMITY, 8)
  assert_eq(@JniRuntime.SENSOR_TYPE_STEP_COUNTER, 19)
  assert_eq(@JniRuntime.SENSOR_TYPE_HEART_RATE, 21)

  assert_eq(@JniRuntime.ALOOPER_EVENT_INPUT, 1)
  assert_eq(@JniRuntime.ALOOPER_EVENT_OUTPUT, 2)
  assert_eq(@JniRuntime.ALOOPER_EVENT_ERROR, 4)
  assert_eq(@JniRuntime.ALOOPER_EVENT_HANGUP, 8)
}

///|
test "NDK §6 host stubs raise unavailable and return safe defaults" {
  if @JniRuntime.is_android() {
    return
  }
  let obj = @JniRuntime.null_object()

  let mut vsync_unavail = false
  @JniRuntime.post_vsync_frame(fn(_ts) { () }) catch {
    e => vsync_unavail = e.is_unavailable()
  }
  assert_true(vsync_unavail)

  let mut vsync_loop_unavail = false
  ignore(@JniRuntime.on_vsync_frames(fn(_ts) { false })) catch {
    e => vsync_loop_unavail = e.is_unavailable()
  }
  assert_true(vsync_loop_unavail)

  let mut bmp_info_unavail = false
  ignore(@JniRuntime.bitmap_info(obj)) catch {
    e => bmp_info_unavail = e.is_unavailable()
  }
  assert_true(bmp_info_unavail)

  let mut bmp_read_unavail = false
  let dst : FixedArray[Byte] = FixedArray::make(16, b'\x00')
  ignore(@JniRuntime.bitmap_read_pixels(obj, dst)) catch {
    e => bmp_read_unavail = e.is_unavailable()
  }
  assert_true(bmp_read_unavail)

  let mut bmp_write_unavail = false
  let pixels = Bytes::make(16, b'\xFF')
  ignore(@JniRuntime.bitmap_write_pixels(obj, pixels[:])) catch {
    e => bmp_write_unavail = e.is_unavailable()
  }
  assert_true(bmp_write_unavail)

  let mut win_present_unavail = false
  @JniRuntime.native_window_present_rgba(0UL, pixels[:], 2, 2) catch {
    e => win_present_unavail = e.is_unavailable()
  }
  assert_true(win_present_unavail)

  let mut hwbuf_alloc_unavail = false
  ignore(@JniRuntime.HardwareBuffer::alloc(16, 1, 0x21, 0x33UL)) catch {
    e => hwbuf_alloc_unavail = e.is_unavailable()
  }
  assert_true(hwbuf_alloc_unavail)

  let mut hwbuf_java_unavail = false
  ignore(@JniRuntime.HardwareBuffer::from_java(obj)) catch {
    e => hwbuf_java_unavail = e.is_unavailable()
  }
  assert_true(hwbuf_java_unavail)

  assert_true(
    !@JniRuntime.sensor_available(@JniRuntime.SENSOR_TYPE_ACCELEROMETER),
  )

  let mut sensor_open_unavail = false
  ignore(@JniRuntime.SensorStream::open(@JniRuntime.SENSOR_TYPE_ACCELEROMETER)) catch {
    e => sensor_open_unavail = e.is_unavailable()
  }
  assert_true(sensor_open_unavail)

  let mut sensor_sub_unavail = false
  ignore(
    @JniRuntime.SensorStream::subscribe(@JniRuntime.SENSOR_TYPE_ACCELEROMETER, fn(
      _batch,
    ) {
      false
    }),
  ) catch {
    e => sensor_sub_unavail = e.is_unavailable()
  }
  assert_true(sensor_sub_unavail)

  let mut sensor_q_unavail = false
  ignore(
    @JniRuntime.SensorStream::to_queue(@JniRuntime.SENSOR_TYPE_ACCELEROMETER),
  ) catch {
    e => sensor_q_unavail = e.is_unavailable()
  }
  assert_true(sensor_q_unavail)

  let mut looper_watch_unavail = false
  ignore(
    @JniRuntime.looper_watch_fd(0, @JniRuntime.ALOOPER_EVENT_INPUT, fn(
      _fd,
      _ev,
    ) {
      false
    }),
  ) catch {
    e => looper_watch_unavail = e.is_unavailable()
  }
  assert_true(looper_watch_unavail)

  let mut shm_create_unavail = false
  ignore(@JniRuntime.shared_memory_create("test_shm", 4096)) catch {
    e => shm_create_unavail = e.is_unavailable()
  }
  assert_true(shm_create_unavail)

  assert_true(@JniRuntime.shared_memory_size(-1) < 0L)
  assert_true(!@JniRuntime.shared_memory_set_prot(-1, 1))

  assert_eq(@JniRuntime.MOTION_AXIS_VSCROLL, 9)
  assert_eq(@JniRuntime.MOTION_AXIS_HSCROLL, 10)
  assert_eq(@JniRuntime.MOTION_AXIS_SCROLL, 26)
  let mut motion_unavail = false
  ignore(@JniRuntime.motion_event_batch(obj, include_history=true)) catch {
    e => motion_unavail = e.is_unavailable()
  }
  assert_true(motion_unavail)
  let sample : @JniRuntime.MotionPointerSample = {
    pointer_id: 0,
    x: 12.5,
    y: 34.0,
    pressure: 1.0,
    size: 0.25,
    tool_type: 1,
  }
  let batch : @JniRuntime.MotionEventBatch = {
    action_masked: 2,
    action_index: 0,
    event_time_ms: 99L,
    button_state: 0,
    meta_state: 0,
    vscroll: 0.0,
    hscroll: 0.0,
    rotary_scroll: 1.5,
    pointers: [sample],
    history_xy: [10.0, 30.0],
  }
  assert_eq(batch, batch)
  assert_true(batch.to_string().contains("MotionEventBatch"))
  assert_true(sample.to_repr().to_string().contains("MotionPointerSample"))
}

///|
async test "await_vsync_frame raises unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut unavail = false
  ignore(@JniRuntime.await_vsync_frame()) catch {
    @JniRuntime.JniError::Exception(_) as e => unavail = e.is_unavailable()
    _ => ()
  }
  assert_true(unavail)
}
