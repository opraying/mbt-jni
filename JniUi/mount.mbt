///|
/// - **Overlay**: higher-order

///|
/// A mounted tree. `rerender` diffs `next` against the tree from the last call.
pub struct Mount {
  activity : @AndroidApp.Activity
  current : @ref.Ref[Host?]
}

///|
priv struct ListBox {
  count : @ref.Ref[Int32]
  key_fn : @ref.Ref[(Int32) -> String]
  row_fn : @ref.Ref[(Int32) -> Node]
  adapter : @AndroidWidget.BaseAdapter
}

///|
struct Host {
  key : String
  tag : Int32
  view : @AndroidView.View
  mut text : String
  mut kids : Array[Host]
  list : ListBox?
  edit_cb : @ref.Ref[((String) -> Unit)?]
  click_cb : @ref.Ref[(() -> Unit)?]
  text_view : @AndroidWidget.TextView?
  edit_view : @AndroidWidget.EditText?
  button : @AndroidWidget.Button?
  /// What an `EditText` shows now, kept by its watcher (the user's typing
  /// included). A `Ref`, not the host: the watcher must not hold the view.
  edit_shown : @ref.Ref[String]
}

///|
fn[T] frame(body : () -> T) -> T {
  @JniRuntime.with_local_frame(512, body) catch {
    _ => body()
  }
}

///|
/// Builds `tree` and makes it the content view of `activity`.
pub fn mount(activity : @AndroidApp.Activity, tree : Node) -> Mount {
  let built = frame(fn() { build(activity, tree, 0, true) })
  activity.set_content_view(built.view)
  { activity, current: @ref.Ref(Some(built)), }
}

///|
/// Diffs `tree` against the last tree and updates the views in place.
pub fn Mount::rerender(self : Mount, tree : Node) -> Unit {
  match self.current.val {
    None => {
      let built = frame(fn() { build(self.activity, tree, 0, true) })
      self.activity.set_content_view(built.view)
      self.current.val = Some(built)
    }
    Some(prev) =>
      self.current.val = Some(
        frame(fn() { reconcile(self.activity, None, prev, tree, 0) }),
      )
  }
}

///|
fn px(_activity : @AndroidApp.Activity, dp : Int32) -> Int32 {
  dp * 3
}

///|
/// One listener for every screen. A new proxy per mount stayed reachable from
/// the previous content view, so handler closures climbed on each unmount.
let insets_proxy : @ref.Ref[@JniRuntime.JObject?] = @ref.Ref(None)

///|
/// targetSdk 35 draws under the status bar and the IME. `fitsSystemWindows`
/// does not include the keyboard, so the root listens for insets and pads
/// itself with system bars plus the IME.
fn bind_insets(root : @AndroidView.View) -> Unit {
  try {
    match insets_proxy.val {
      None => {
        let proxy = @JniRuntime.implement(
          [b"android/view/View$OnApplyWindowInsetsListener"],
          fn(name, args) {
            if name == "onApplyWindowInsets" && args.length() >= 2 {
              match (args[0], args[1]) {
                (Some(view_obj), Some(insets_obj)) => {
                  pad_for_insets(view_obj, insets_obj)
                  Some(insets_obj)
                }
                _ => None
              }
            } else {
              None
            }
          },
        )
        insets_proxy.val = Some(proxy)
      }
      Some(_) => ()
    }
    match insets_proxy.val {
      None => ()
      Some(proxy) => {
        let listener = @AndroidView.View_OnApplyWindowInsetsListener::from_jobject(
          proxy,
        )
        root.set_on_apply_window_insets_listener(listener)
        root.request_apply_insets()
      }
    }
  } catch {
    _ => ()
  }
}

///|
fn pad_for_insets(
  view_obj : @JniRuntime.JObject,
  insets_obj : @JniRuntime.JObject,
) -> Unit {
  let view = @AndroidView.View::from_jobject(view_obj)
  let insets = @AndroidView.WindowInsets::from_jobject(insets_obj)
  let extra = 12
  let (in_l, in_t, in_r, in_b) = if @AndroidView.WindowInsets::get_insets_available() &&
    @AndroidView.WindowInsets_Type::system_bars_available() &&
    @AndroidView.WindowInsets_Type::ime_available() {
    try {
      let bars = insets.get_insets(
        @AndroidView.WindowInsets_Type::system_bars(),
      )
      let ime = insets.get_insets(@AndroidView.WindowInsets_Type::ime())
      let ime_bottom = ime.get_bottom()
      let bars_bottom = bars.get_bottom()
      let bottom = if ime_bottom > bars_bottom {
        ime_bottom
      } else {
        bars_bottom
      }
      (bars.get_left(), bars.get_top(), bars.get_right(), bottom)
    } catch {
      _ =>
        (
          insets.system_window_inset_left(),
          insets.system_window_inset_top(),
          insets.system_window_inset_right(),
          insets.system_window_inset_bottom(),
        )
    }
  } else {
    (
      insets.system_window_inset_left(),
      insets.system_window_inset_top(),
      insets.system_window_inset_right(),
      insets.system_window_inset_bottom(),
    )
  }
  view.set_padding(in_l + extra, in_t + extra, in_r + extra, in_b + extra)
}

///|
fn place(
  layout : @AndroidWidget.LinearLayout,
  child : @AndroidView.View,
  fill : Bool,
  horizontal : Bool,
) -> Unit {
  let params = if fill {
    @AndroidWidget.LinearLayout_LayoutParams::new_float(-1, 0, 1.0)
  } else if horizontal {
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0)
  } else {
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  }
  layout.add_view_layout_params(child, params)
}

///|
fn build(
  activity : @AndroidApp.Activity,
  node : Node,
  index : Int32,
  inset : Bool,
) -> Host {
  let key = node_key(node, index)
  let click_cb = @ref.Ref(node.on_click)
  let edit_cb = @ref.Ref(node.on_change)
  if node.tag == 1 || node.tag == 2 {
    let layout = @AndroidWidget.LinearLayout::new(activity)
    layout.set_orientation(if node.tag == 2 { 0 } else { 1 })
    let pad = px(activity, 12)
    layout.set_padding(pad, pad, pad, pad)
    if inset {
      bind_insets(layout.as_view())
    }
    let kids = []
    let mut i = 0
    while i < node.kids.length() {
      let child = build(activity, node.kids[i], i, false)
      place(layout, child.view, child.tag == 6, node.tag == 2)
      kids.push(child)
      i = i + 1
    }
    host_of(
      key,
      node.tag,
      layout.as_view(),
      "",
      kids,
      None,
      edit_cb,
      click_cb,
      None,
      None,
      None,
    )
  } else if node.tag == 3 {
    let view = @AndroidWidget.TextView::new(activity)
    view.set_text(node.text)
    view.set_text_color(0xFF000000)
    host_of(
      key,
      3,
      view.as_view(),
      node.text,
      [],
      None,
      edit_cb,
      click_cb,
      Some(view),
      None,
      None,
    )
  } else if node.tag == 4 {
    let view = @AndroidWidget.Button::new(activity)
    view.set_text(node.text)
    try {
      let listener = @AndroidView.View_OnClickListener::implement(fn(_v) {
        match click_cb.val {
          Some(f) => f()
          None => ()
        }
      })
      view.set_on_click_listener(Some(listener))
    } catch {
      _ => ()
    }
    host_of(
      key,
      4,
      view.as_view(),
      node.text,
      [],
      None,
      edit_cb,
      click_cb,
      None,
      None,
      Some(view),
    )
  } else if node.tag == 5 {
    let view = @AndroidWidget.EditText::new(activity)
    view.set_text(node.text)
    view.set_hint("note")
    view.set_text_color(0xFF000000)
    view.set_minimum_height(px(activity, 48))
    view.set_background_color(0xFFE8E8E8)
    // edit_shown follows what the user typed, so a rerender back to the
    // last rendered value (a cleared draft) still patches the view. The
    // watcher captures only the Ref: capturing the host would hold the
    // EditText from its own listener through a global ref (a leak).
    let shown = @ref.Ref(node.text)
    try {
      let watcher = watch_edit(edit_cb, fn(text) { shown.val = text })
      view.add_text_changed_listener(watcher)
    } catch {
      _ => ()
    }
    host_of(
      key,
      5,
      view.as_view(),
      node.text,
      [],
      None,
      edit_cb,
      click_cb,
      None,
      Some(view),
      None,
      shown~,
    )
  } else if node.tag == 6 {
    let count = @ref.Ref(node.count)
    let key_fn = @ref.Ref(
      match node.key_fn {
        Some(f) => f
        None => fn(_i) { "" }
      },
    )
    let row_fn = @ref.Ref(
      match node.row_fn {
        Some(f) => f
        None => fn(_i) { text("") }
      },
    )
    let list = @AndroidWidget.ListView::new(activity)
    let adapter = @AndroidWidget.base_adapter(
      fn() { count.val },
      fn(i) { @JavaLang.Object::from_string((key_fn.val)(i)) },
      fn(i) { i.to_int64() },
      fn(i, convert, parent) {
        ignore(parent)
        let label = node_label((row_fn.val)(i))
        match convert {
          Some(old) =>
            match @AndroidWidget.TextView::cast(old) {
              Some(row) => {
                row.set_text(label)
                Some(row.as_view())
              }
              None => Some(fresh_row(activity, label))
            }
          None => Some(fresh_row(activity, label))
        }
      },
    )
    list.set_adapter(adapter)
    let boxed = { count, key_fn, row_fn, adapter, }
    host_of(
      key,
      6,
      list.as_view(),
      "",
      [],
      Some(boxed),
      edit_cb,
      click_cb,
      None,
      None,
      None,
    )
  } else if node.tag == 8 {
    let view = @AndroidWidget.ImageView::new(activity)
    view.set_minimum_height(px(activity, 24))
    view.set_background_color(node.color)
    host_of(
      key,
      8,
      view.as_view(),
      "",
      [],
      None,
      edit_cb,
      click_cb,
      None,
      None,
      None,
    )
  } else {
    let view = @AndroidView.View::new(activity)
    view.set_minimum_height(px(activity, node.count))
    host_of(key, 7, view, "", [], None, edit_cb, click_cb, None, None, None)
  }
}

///|
fn fresh_row(
  activity : @AndroidApp.Activity,
  label : String,
) -> @AndroidView.View {
  let row = @AndroidWidget.TextView::new(activity)
  row.set_text(label)
  row.set_text_color(0xFF000000)
  row.as_view()
}

///|
fn node_label(node : Node) -> String {
  node.text
}

///|
fn watch_edit(
  cb : @ref.Ref[((String) -> Unit)?],
  shown : (String) -> Unit,
) -> @AndroidText.TextWatcher raise @JniRuntime.JniError {
  let proxy = @JniRuntime.implement([b"android/text/TextWatcher"], fn(
    name,
    args,
  ) {
    if name == "afterTextChanged" && args.length() > 0 {
      match args[0] {
        None => ()
        Some(obj) => {
          let text = @AndroidText.Editable::from_jobject(obj).to_string_()
          shown(text)
          match cb.val {
            Some(f) => f(text)
            None => ()
          }
        }
      }
    }
    None
  })
  @AndroidText.TextWatcher::from_jobject(proxy)
}

///|
fn host_of(
  key : String,
  tag : Int32,
  view : @AndroidView.View,
  text : String,
  kids : Array[Host],
  list : ListBox?,
  edit_cb : @ref.Ref[((String) -> Unit)?],
  click_cb : @ref.Ref[(() -> Unit)?],
  text_view : @AndroidWidget.TextView?,
  edit_view : @AndroidWidget.EditText?,
  button : @AndroidWidget.Button?,
  shown~ : @ref.Ref[String] = @ref.Ref(""),
) -> Host {
  {
    key,
    tag,
    view,
    text,
    kids,
    list,
    edit_cb,
    click_cb,
    text_view,
    edit_view,
    button,
    edit_shown: shown,
  }
}

///|
fn reconcile(
  activity : @AndroidApp.Activity,
  parent : @AndroidWidget.LinearLayout?,
  old : Host,
  node : Node,
  index : Int32,
) -> Host {
  let key = node_key(node, index)
  if old.tag != node.tag || old.key != key {
    match parent {
      None => ()
      Some(layout) => layout.remove_view(old.view)
    }
    let built = build(activity, node, index, false)
    match parent {
      None => activity.set_content_view(built.view)
      Some(layout) =>
        place(layout, built.view, built.tag == 6, layout.orientation() == 0)
    }
    built
  } else {
    patch(old, node)
    if node.tag == 1 || node.tag == 2 {
      match @AndroidWidget.LinearLayout::cast(old.view) {
        None => ()
        Some(layout) =>
          old.kids = sync_kids(activity, layout, old.kids, node.kids)
      }
    }
    old
  }
}

///|
fn patch(host : Host, node : Node) -> Unit {
  host.click_cb.val = node.on_click
  host.edit_cb.val = node.on_change
  match host.edit_view {
    Some(view) =>
      if host.edit_shown.val != node.text {
        view.set_text(node.text)
      }
    None => ()
  }
  if host.text != node.text {
    match host.text_view {
      Some(view) => view.set_text(node.text)
      None => ()
    }
    match host.button {
      Some(view) => view.set_text(node.text)
      None => ()
    }
    host.text = node.text
  }
  match host.list {
    None => ()
    Some(list) => {
      list.count.val = node.count
      match node.key_fn {
        Some(f) => list.key_fn.val = f
        None => ()
      }
      match node.row_fn {
        Some(f) => list.row_fn.val = f
        None => ()
      }
      // Row closures are opaque, so one notify refreshes visible rows.
      // It does not build a view per index.
      list.adapter.notify_data_set_changed()
    }
  }
}

///|
fn sync_kids(
  activity : @AndroidApp.Activity,
  layout : @AndroidWidget.LinearLayout,
  old : Array[Host],
  kids : Array[Node],
) -> Array[Host] {
  let taken : Array[Bool] = []
  let mut i = 0
  while i < old.length() {
    taken.push(false)
    i = i + 1
  }
  let out : Array[Host] = []
  let fresh : Array[Bool] = []
  let old_at : Array[Int32] = []
  i = 0
  while i < kids.length() {
    let k = node_key(kids[i], i)
    let mut found = -1
    let mut j = 0
    while j < old.length() {
      if !taken[j] && old[j].key == k && old[j].tag == kids[i].tag {
        found = j
        break
      }
      j = j + 1
    }
    if found >= 0 {
      taken[found] = true
      let host = old[found]
      patch(host, kids[i])
      if host.tag == 1 || host.tag == 2 {
        match @AndroidWidget.LinearLayout::cast(host.view) {
          None => ()
          Some(inner) =>
            host.kids = sync_kids(activity, inner, host.kids, kids[i].kids)
        }
      }
      out.push(host)
      fresh.push(false)
      old_at.push(found)
    } else {
      out.push(build(activity, kids[i], i, false))
      fresh.push(true)
      old_at.push(-1)
    }
    i = i + 1
  }
  i = 0
  while i < old.length() {
    if !taken[i] {
      release_host(old[i])
      layout.remove_view(old[i].view)
    }
    i = i + 1
  }
  if order_kept(old_at) {
    i = 0
    while i < out.length() {
      if fresh[i] {
        place_at(layout, out[i], i)
      }
      i = i + 1
    }
  } else {
    // The views already have layout params. Reordering must not construct them again.
    layout.remove_all_views()
    i = 0
    while i < out.length() {
      layout.add_view(out[i].view)
      i = i + 1
    }
  }
  out
}

///|
fn order_kept(indexes : Array[Int32]) -> Bool {
  let mut prev = -1
  let mut i = 0
  while i < indexes.length() {
    if indexes[i] >= 0 {
      if indexes[i] < prev {
        return false
      }
      prev = indexes[i]
    }
    i = i + 1
  }
  true
}

///|
fn place_at(
  layout : @AndroidWidget.LinearLayout,
  host : Host,
  index : Int32,
) -> Unit {
  let horizontal = layout.orientation() == 0
  let params = if host.tag == 6 {
    @AndroidWidget.LinearLayout_LayoutParams::new_float(-1, 0, 1.0)
  } else if horizontal {
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0)
  } else {
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  }
  layout.add_view_int_layout_params(host.view, index, params)
}

///|
fn release_host(host : Host) -> Unit {
  host.click_cb.val = None
  host.edit_cb.val = None
  match host.list {
    None => ()
    Some(list) => @JniRuntime.release_adapter(list.adapter.as_jobject())
  }
  let mut i = 0
  while i < host.kids.length() {
    release_host(host.kids[i])
    i = i + 1
  }
}

///|
/// Item count of the list at root child `index`, or `-1` if it is not a list.
pub fn Mount::list_count_at(self : Mount, index : Int32) -> Int32 {
  match self.current.val {
    None => -1
    Some(root) =>
      if index < 0 || index >= root.kids.length() {
        -1
      } else {
        match @AndroidWidget.ListView::cast(root.kids[index].view) {
          None => -1
          Some(list) =>
            match list.adapter() {
              None => -1
              Some(adapter) => adapter.count()
            }
        }
      }
  }
}

///|
/// Scrolls the list at root child `index` to `position`.
pub fn Mount::scroll_list(
  self : Mount,
  index : Int32,
  position : Int32,
) -> Unit {
  match self.current.val {
    None => ()
    Some(root) =>
      if index >= 0 && index < root.kids.length() {
        match @AndroidWidget.ListView::cast(root.kids[index].view) {
          Some(list) => list.set_selection(position)
          None => ()
        }
      }
  }
}

///|
/// Releases every view, adapter and callback of the tree.
pub fn Mount::unmount(self : Mount) -> Unit {
  match self.current.val {
    None => ()
    Some(host) => {
      release_host(host)
      // The Activity keeps the last content view. Leave a blank one so the
      // old tree, including its insets listener, can be collected.
      let blank = @AndroidView.View::new(self.activity)
      self.activity.set_content_view(blank)
    }
  }
  self.current.val = None
}
