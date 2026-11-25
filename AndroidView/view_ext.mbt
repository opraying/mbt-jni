///|
/// - **Overlay**: builder-values

///|
/// Add `child` (any `IsView` subtype) to this `ViewGroup` without calling `.as_view()`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[V : IsView] ViewGroup::add_view_typed(
  self : ViewGroup,
  child : V,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  self.add_view(child.as_view())
}

///|
/// Add `child` (any `IsView` subtype) with `params` (any `IsViewGroup_LayoutParams`
/// subtype) to this `ViewGroup` without manual upcasts.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[V : IsView, L : IsViewGroup_LayoutParams] ViewGroup::add_view_layout_typed(
  self : ViewGroup,
  child : V,
  params : L,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  self.add_view_layout_params(
    child.as_view(),
    params.as_view_group_layout_params(),
  )
}

///|
/// Remove `child` (any `IsView` subtype) from this `ViewGroup` without calling `.as_view()`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[V : IsView] ViewGroup::remove_view_typed(
  self : ViewGroup,
  child : V,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  self.remove_view(child.as_view())
}

///|
/// Add `child` (any `IsView` subtype) to `parent` (any `IsViewGroup` subtype)
/// without calling `.as_view_group()` or `.as_view()`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[G : IsViewGroup, V : IsView] add_view_typed(
  parent : G,
  child : V,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  parent.as_view_group().add_view(child.as_view())
}

///|
/// Add `child` (any `IsView` subtype) with `params` (any `IsViewGroup_LayoutParams`
/// subtype) to `parent` (any `IsViewGroup` subtype) without manual upcasts.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[G : IsViewGroup, V : IsView, L : IsViewGroup_LayoutParams] add_view_layout_typed(
  parent : G,
  child : V,
  params : L,
) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  parent
  .as_view_group()
  .add_view_layout_params(child.as_view(), params.as_view_group_layout_params())
}

///|
/// Register a click listener on any `IsView` subtype without `.as_view()`.
/// Returns `Subscription::empty()` safely on non-Android hosts.
pub fn[V : IsView] on_click_typed(
  view : V,
  handler : (View) -> Unit,
) -> @JniRuntime.Subscription {
  if !@JniRuntime.is_android() {
    return @JniRuntime.Subscription::empty()
  }
  view.as_view().on_click(handler)
}

///|
/// Apply system bar padding on any `IsView` subtype without `.as_view()`.
/// Returns `Subscription::empty()` safely on non-Android hosts.
pub fn[V : IsView] apply_system_bar_padding_typed(
  view : V,
  include_display_cutout~ : Bool = true,
  include_ime~ : Bool = false,
  left~ : Bool = true,
  top~ : Bool = true,
  right~ : Bool = true,
  bottom~ : Bool = true,
) -> @JniRuntime.Subscription {
  view
  .as_view()
  .apply_system_bar_padding(
    include_display_cutout~,
    include_ime~,
    left~,
    top~,
    right~,
    bottom~,
  )
}
