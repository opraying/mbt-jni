///|
test "system_bars_appearance_flags computes light status and nav bits" {
  let both_mask = WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS |
    WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS
  assert_eq(system_bars_appearance_flags(false, false), (0, both_mask))
  assert_eq(
    system_bars_appearance_flags(true, false),
    (WindowInsetsController_APPEARANCE_LIGHT_STATUS_BARS, both_mask),
  )
  assert_eq(
    system_bars_appearance_flags(false, true),
    (WindowInsetsController_APPEARANCE_LIGHT_NAVIGATION_BARS, both_mask),
  )
  assert_eq(
    system_bars_appearance_flags(true, true),
    (both_mask, both_mask),
  )
}
