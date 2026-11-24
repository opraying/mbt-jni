///|
test "AndroidxSwiperefreshlayoutWidget exposes SwipeRefreshLayout and CircularProgressDrawable" {
  assert_eq(
    @AndroidxSwiperefreshlayoutWidget.SwipeRefreshLayout::static_class_name(),
    Some(b"androidx/swiperefreshlayout/widget/SwipeRefreshLayout"),
  )
  assert_eq(
    @AndroidxSwiperefreshlayoutWidget.CircularProgressDrawable::static_class_name(),
    Some(b"androidx/swiperefreshlayout/widget/CircularProgressDrawable"),
  )
}
