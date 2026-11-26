///|
/// A MoonBit `RecyclerView.Adapter` (generated stub
/// `mbt.sub.androidx.recyclerview.widget.RecyclerView$Adapter`).
priv struct Rows {
  size : Int32
  created : Ref[Int32]
  bound : Array[Int32]
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with fn item_count(
  self,
  _host,
) {
  self.size
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with fn on_create_view_holder(
  self,
  _host,
  parent,
  _view_type,
) {
  self.created.val = self.created.val + 1
  @AndroidxRecyclerviewWidget.RecyclerView_ViewHolder::new_subclass(
    @AndroidView.View::new(parent.context()),
  )
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for Rows with fn on_bind_view_holder(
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
  let rows = Rows::{ size: 3, created: { val: 0, }, bound: [], }
  let count : Ref[Int32] = { val: -1, }
  let failed : Ref[String] = { val: "", }
  let ok = on_main(fn() {
    try {
      let adapter = @AndroidxRecyclerviewWidget.RecyclerView_Adapter::from_impl(
        rows,
      )
      count.val = adapter.item_count()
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
  let rows = Rows::{ size: 3, created: { val: 0, }, bound: [], }
  let children : Ref[Int32] = { val: -1, }
  let failed : Ref[String] = { val: "", }
  let ok = on_main(fn() {
    try {
      let list = @AndroidxRecyclerviewWidget.RecyclerView::new(context)
      list.set_layout_manager(
        Some(@AndroidxRecyclerviewWidget.LinearLayoutManager::new(context)),
      )
      list.set_adapter(
        Some(@AndroidxRecyclerviewWidget.RecyclerView_Adapter::from_impl(rows)),
      )
      // MeasureSpec.EXACTLY | 1000
      let spec = 0x40000000 | 1000
      list.measure(spec, spec)
      list.layout(0, 0, 1000, 1000)
      children.val = list.child_count()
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

///|
priv struct TypedRows {
  recycled : Array[Int32]
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn item_count(
  _self,
  _host,
) {
  4
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn get_item_view_type(
  _self,
  _host,
  position,
) {
  10 + position
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn get_item_id(
  _self,
  _host,
  position,
) {
  1000L + position.to_int64()
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn on_create_view_holder(
  _self,
  _host,
  parent,
  _view_type,
) {
  @AndroidxRecyclerviewWidget.RecyclerView_ViewHolder::new_subclass(
    @AndroidView.View::new(parent.context()),
  )
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn on_bind_view_holder(
  _self,
  _host,
  _holder,
  _position,
) {
  ()
}

///|
impl @AndroidxRecyclerviewWidget.RecyclerView_AdapterImpl for TypedRows with fn on_view_recycled(
  self,
  host,
  holder,
) {
  host.super_on_view_recycled(holder)
  self.recycled.push(holder.adapter_position())
}

///|
/// port-status: subclass
test "RecyclerView.Adapter overrides getItemViewType, getItemId, and onViewRecycled" {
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
  let typed = TypedRows::{ recycled: [], }
  let view_type : Ref[Int32] = { val: -1, }
  let item_id : Ref[Int64] = { val: -1L, }
  let failed : Ref[String] = { val: "", }
  let ok = on_main(fn() {
    try {
      let adapter = @AndroidxRecyclerviewWidget.RecyclerView_Adapter::from_impl(
        typed,
      )
      adapter.set_has_stable_ids(true)
      view_type.val = adapter.get_item_view_type(2)
      item_id.val = adapter.get_item_id(2)
      let list = @AndroidxRecyclerviewWidget.RecyclerView::new(context)
      let holder = adapter.create_view_holder(list, view_type.val)
      adapter.on_view_recycled(holder)
    } catch {
      e => failed.val = e.to_string()
    }
  })
  assert_true(ok)
  assert_eq(failed.val, "")
  assert_eq(view_type.val, 12)
  assert_eq(item_id.val, 1002L)
  assert_eq(typed.recycled.length(), 1)
}
