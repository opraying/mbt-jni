///|
/// - **Overlay**: higher-order

///|
priv struct DrawHostImpl {
  on_draw_fn : (View, @AndroidGraphics.Canvas) -> Unit
  on_size_changed_fn : ((View, Int32, Int32, Int32, Int32) -> Unit)?
}

///|
impl ViewImpl for DrawHostImpl with fn on_draw(self, host, canvas) {
  host.super_on_draw(canvas)
  (self.on_draw_fn)(host, canvas)
}

///|
impl ViewImpl for DrawHostImpl with fn on_size_changed(
  self,
  host,
  w,
  h,
  oldw,
  oldh,
) {
  host.super_on_size_changed(w, h, oldw, oldh)
  match self.on_size_changed_fn {
    Some(f) => f(host, w, h, oldw, oldh)
    None => ()
  }
}

///|
/// Creates a zero-Java custom drawing `View` backed by the `mbt.sub.android.view.View`
/// subclass stub, delegating `onDraw` and optional `onSizeChanged` to MoonBit closures.
pub fn View::new_draw_host(
  context : &@AndroidContent.IsContext,
  on_draw~ : (View, @AndroidGraphics.Canvas) -> Unit,
  on_size_changed? : (View, Int32, Int32, Int32, Int32) -> Unit,
) -> View raise @JniRuntime.JniError {
  View::from_impl(
    DrawHostImpl::{ on_draw_fn: on_draw, on_size_changed_fn: on_size_changed, },
    context.as_context(),
  )
}

///|
/// Creates a zero-Java `View` that draws `render_node` onto hardware-accelerated
/// canvases via `Canvas::draw_render_node`.
pub fn View::new_render_node_host(
  context : &@AndroidContent.IsContext,
  render_node : @AndroidGraphics.RenderNode,
) -> View raise @JniRuntime.JniError {
  View::new_draw_host(context, on_draw=fn(_view, canvas) {
    if canvas.is_hardware_accelerated() &&
      @AndroidGraphics.Canvas::draw_render_node_available() {
      canvas.draw_render_node(render_node) catch {
        _ => ()
      }
    }
  })
}

///|
priv struct BatchDrawHostImpl {
  on_draw_fn : (View, @AndroidGraphics.DrawBatch, Int32, Int32) -> Unit
  on_size_changed_fn : ((View, Int32, Int32, Int32, Int32) -> Unit)?
  batch : @AndroidGraphics.DrawBatch
  mut direct_buf : @JniRuntime.DirectBuffer?
  mut width : Int32
  mut height : Int32
}

///|
fn ensure_host_direct_buf(
  impl_ : BatchDrawHostImpl,
  needed : Int32,
) -> @JniRuntime.DirectBuffer? {
  let min_need = if needed > 0 { needed } else { 1 }
  match impl_.direct_buf {
    Some(existing) if existing.capacity() >= min_need => Some(existing)
    _ => {
      let mut cap = 4096
      while cap < min_need && cap < 0x4000_0000 {
        cap = cap * 2
      }
      if cap < min_need {
        cap = min_need
      }
      let fresh = @JniRuntime.DirectBuffer::alloc(cap)
      if fresh is Some(_) {
        impl_.direct_buf = fresh
      }
      fresh
    }
  }
}

///|
impl ViewImpl for BatchDrawHostImpl with fn on_draw(self, host, canvas) {
  host.super_on_draw(canvas)
  self.batch.clear()
  (self.on_draw_fn)(host, self.batch, self.width, self.height)
  let n = self.batch.byte_length()
  if n <= 0 {
    return
  }
  match ensure_host_direct_buf(self, n) {
    Some(buf) =>
      if self.batch.write_to_direct_buffer(buf) == n {
        ignore(canvas.execute_batch_buffer(buf, length=n))
      }
    None => ignore(canvas.execute_batch(self.batch))
  }
}

///|
impl ViewImpl for BatchDrawHostImpl with fn on_size_changed(
  self,
  host,
  w,
  h,
  oldw,
  oldh,
) {
  host.super_on_size_changed(w, h, oldw, oldh)
  self.width = w
  self.height = h
  match self.on_size_changed_fn {
    Some(f) => f(host, w, h, oldw, oldh)
    None => ()
  }
}

///|
/// Creates a `View` backed by `mbt.sub.android.view.View` that encodes frame
/// draw commands into a reusable `DrawBatch` + `DirectBuffer` and submits them
/// to `Canvas` via `MbtCanvasBridge.executeBuffer` in **1 JNI call per frame**.
pub fn View::new_batch_draw_host(
  context : &@AndroidContent.IsContext,
  on_draw~ : (View, @AndroidGraphics.DrawBatch, Int32, Int32) -> Unit,
  on_size_changed? : (View, Int32, Int32, Int32, Int32) -> Unit,
) -> View raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  View::from_impl(
    BatchDrawHostImpl::{
      on_draw_fn: on_draw,
      on_size_changed_fn: on_size_changed,
      batch: @AndroidGraphics.DrawBatch::new(),
      direct_buf: None,
      width: 0,
      height: 0,
    },
    context.as_context(),
  )
}

///|
/// Registers a `Choreographer.FrameCallback` on the current Looper's `Choreographer`
/// and returns a `Subscription` whose `cancel()` removes it idempotently.
pub fn on_vsync_frame(
  handler : (Int64) -> Unit,
) -> @JniRuntime.Subscription raise @JniRuntime.JniError {
  let choreographer = match Choreographer::instance() {
    Some(c) => c
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.JniError::Missing
    }
  }
  let cb = Choreographer_FrameCallback::implement(fn(frame_time_nanos) {
    handler(frame_time_nanos)
  })
  choreographer.post_frame_callback(cb)
  @JniRuntime.check_jni()
  let weak_choreographer = @JniRuntime.WeakRef::new(choreographer)
  @JniRuntime.Subscription::new(fn() {
    match weak_choreographer.get() {
      Some(c) => {
        c.remove_frame_callback(cb)
        @JniRuntime.check_jni() catch {
          _ => ()
        }
      }
      None => ()
    }
  })
}
