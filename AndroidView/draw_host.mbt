///|
priv struct DrawHostImpl {
  on_draw_fn : (View, @AndroidGraphics.Canvas) -> Unit
  on_size_changed_fn : ((View, Int, Int, Int, Int) -> Unit)?
}

///|
impl ViewImpl for DrawHostImpl with on_draw(self, host, canvas) {
  host.super_on_draw(canvas)
  (self.on_draw_fn)(host, canvas)
}

///|
impl ViewImpl for DrawHostImpl with on_size_changed(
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
  on_size_changed? : (View, Int, Int, Int, Int) -> Unit,
) -> View raise @JniRuntime.JniError {
  View::from_impl(
    DrawHostImpl::{ on_draw_fn: on_draw, on_size_changed_fn: on_size_changed },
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
    if canvas.is_hardware_accelerated() {
      canvas.draw_render_node(render_node)
    }
  })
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
