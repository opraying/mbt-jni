///|
/// - **Overlay**: raii-async

///|
/// Save the current `Canvas` state and always restore to that save count when `f` returns or raises.
pub fn[R] Canvas::with_save(self : Canvas, f : () -> R raise?) -> R raise? {
  let count = self.save()
  defer self.restore_to_count(count)
  f()
}

///|
/// Save the `Canvas` state, translate by `(dx, dy)`, run `f`, and always restore.
pub fn[R] Canvas::with_translate(
  self : Canvas,
  dx : Float,
  dy : Float,
  f : () -> R raise?,
) -> R raise? {
  let count = self.save()
  defer self.restore_to_count(count)
  self.translate(dx, dy)
  f()
}

///|
/// Save the `Canvas` state, apply `clip_rect(left, top, right, bottom)`, run `f`, and always restore.
pub fn[R] Canvas::with_clip_rect(
  self : Canvas,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  f : () -> R raise?,
) -> R raise? {
  let count = self.save()
  defer self.restore_to_count(count)
  ignore(self.clip_rect_float_float_float_float(left, top, right, bottom))
  f()
}
