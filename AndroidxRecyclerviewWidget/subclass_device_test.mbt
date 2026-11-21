///|
/// A MoonBit `RecyclerView.Adapter` (generated stub
/// `mbt.sub.androidx.recyclerview.widget.RecyclerView$Adapter`).
priv struct Rows {
  size : Int
  created : Ref[Int]
  bound : Array[Int]
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with get_item_count(
  self,
  _host,
) {
  self.size
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with on_create_view_holder(
  self,
  _host,
  parent,
  _view_type,
) {
  self.created.val = self.created.val + 1
  @AndroidxRecyclerviewWidget.RecyclerView_ViewHolder::new_subclass(
    @AndroidView.View::new(parent.get_context()),
  )
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with on_bind_view_holder(
  self,
  _host,
  _holder,
  position,
) {
  self.bound.push(position)
}

///|
/// port-status: subclass
test "Java calls a MoonBit RecyclerView.Adapter" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match harness_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let rows = Rows::{ size: 3, created: { val: 0 }, bound: [] }
  let count : Ref[Int] = { val: -1 }
  let failed : Ref[String] = { val: "" }
  let ok = on_main(fn() {
    try {
      let adapter = @AndroidxRecyclerviewWidget.RecyclerView_Adapter::from_impl(rows)
      count.val = adapter.get_item_count()
      let list = @AndroidxRecyclerviewWidget.RecyclerView::new(context)
      // createViewHolder / bindViewHolder are final Java methods that call
      // the abstract onCreateViewHolder / onBindViewHolder.
      let holder = adapter.create_view_holder(list, 0)
      adapter.bind_view_holder(holder, 2)
    } catch {
      e => failed.val = e.to_string()
    }
  })
  assert_true(ok)
  assert_eq(failed.val, "")
  assert_eq(count.val, 3)
  assert_eq(rows.created.val, 1)
  assert_eq(rows.bound, [2])
}

///|
/// port-status: subclass
test "RecyclerView lays out rows from a MoonBit adapter" {
  if !@JniHarness.on_device() {
    return
  }
  let context = match harness_context() {
    None => {
      assert_true(false)
      return
    }
    Some(c) => c
  }
  let rows = Rows::{ size: 3, created: { val: 0 }, bound: [] }
  let children : Ref[Int] = { val: -1 }
  let failed : Ref[String] = { val: "" }
  let ok = on_main(fn() {
    try {
      let list = @AndroidxRecyclerviewWidget.RecyclerView::new(context)
      list.set_layout_manager(
        Some(@AndroidxRecyclerviewWidget.LinearLayoutManager::new(context)),
      )
      list.set_adapter(Some(@AndroidxRecyclerviewWidget.RecyclerView_Adapter::from_impl(rows)))
      // MeasureSpec.EXACTLY | 1000
      let spec = 0x40000000 | 1000
      list.measure(spec, spec)
      list.layout(0, 0, 1000, 1000)
      children.val = list.get_child_count()
    } catch {
      e => failed.val = e.to_string()
    }
  })
  assert_true(ok)
  assert_eq(failed.val, "")
  assert_eq(children.val, 3)
  assert_eq(rows.created.val, 3)
  assert_eq(rows.bound, [0, 1, 2])
}
