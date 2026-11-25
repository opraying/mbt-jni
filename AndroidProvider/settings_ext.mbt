///|
/// - **Overlay**: builder-values

///|
/// True when Android's global `"animator_duration_scale"` setting is `0.0`.
/// Falls back to `false` when the setting is unset (`1.0` default).
pub fn[C : @AndroidContent.IsContext] is_reduce_motion_enabled(
  ctx : C,
) -> Bool raise @JniRuntime.JniError {
  let cr = ctx.as_context().content_resolver()
  let scale = Settings_Global::get_float_float(
    cr,
    Settings_Global_ANIMATOR_DURATION_SCALE,
    (1.0 : Float),
  )
  @JniRuntime.check_jni()
  scale == (0.0 : Float)
}
