///|
let items : @ref.Ref[Array[String]] = @ref.Ref(["hello", "world", "moonbit"])

///|
let filtered : @ref.Ref[Array[String]] = @ref.Ref(["hello", "world", "moonbit"])

///|
let subs : @ref.Ref[Array[@JniRuntime.Subscription]] = @ref.Ref([])

///|
let list_view_ref : @ref.Ref[@AndroidWidget.ListView?] = @ref.Ref(None)

///|
let status_ref : @ref.Ref[@AndroidWidget.TextView?] = @ref.Ref(None)

///|
fn row_count() -> Int {
  filtered.val.length()
}

///|
fn row_item(index : Int) -> @JavaLang.Object? {
  @JavaLang.Object::from_string(filtered.val[index])
}

///|
fn row_id(index : Int) -> Int64 {
  index.to_int64()
}

///|
fn row_view(
  index : Int,
  convert : @AndroidView.View?,
  parent : @AndroidView.ViewGroup,
) -> @AndroidView.View? {
  let ctx = parent.context()
  let tv = match convert {
    Some(old) =>
      match @AndroidWidget.TextView::cast(old) {
        Some(existing) => existing
        None => @AndroidWidget.TextView::new(ctx)
      }
    None => @AndroidWidget.TextView::new(ctx)
  }
  tv.set_text(filtered.val[index])
  Some(tv.as_view())
}

///|
async fn fetch_bytes(url : String) -> Bytes raise @JniRuntime.JniError {
  @JniRuntime.run_blocking(() => {
    @JavaNet.URL::new(url)
    .open_connection()
    .input_stream()
    .read_all_bytes()
    .to_bytes()
  })
}

///|
fn apply_filter(query : String) -> Unit {
  let out : Array[String] = []
  for item in items.val {
    if query == "" || item.contains(query) {
      out.push(item)
    }
  }
  filtered.val = out
  match list_view_ref.val {
    Some(lv) =>
      match lv.adapter() {
        Some(adapter) =>
          match @AndroidWidget.BaseAdapter::cast(adapter) {
            Some(ba) => ba.notify_data_set_changed()
            None => ()
          }
        None => ()
      }
    None => ()
  }
}

///|
fn probe_api_35_text_bounds(label : @AndroidWidget.TextView) -> String {
  if @AndroidWidget.TextView::use_bounds_for_width_available() {
    try {
      let flag = label.use_bounds_for_width()
      "API 35 useBoundsForWidth=\{flag}"
    } catch {
      e =>
        if e.is_unavailable() {
          "API 35 unavailable"
        } else {
          "API 35 error: \{e.domain()}"
        }
    }
  } else {
    "API 35 unavailable (floor API 33)"
  }
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("showcase")
  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)

  let status = @AndroidWidget.TextView::new(activity)
  status_ref.val = Some(status)
  status.set_text(probe_api_35_text_bounds(status))

  let filter = @AndroidWidget.EditText::new(activity)
  filter.set_hint("Filter items...")
  subs.val.push(
    filter.on_text_changed(fn(_et, text) { apply_filter(text) }),
  )

  let fetch_btn = @AndroidWidget.Button::new(activity)
  fetch_btn.set_text("Fetch")
  let weak_status = @JniRuntime.WeakRef::new(status)
  subs.val.push(
    fetch_btn.on_click(fn(_v) {
      @JniRuntime.run_async(async fn() {
        let msg = try {
          match
            @JniRuntime.with_timeout_ms(5000, async fn() {
              fetch_bytes("https://example.com")
            }) {
            Some(bytes) => "fetched \{bytes.length()} bytes"
            None => "fetch timed out"
          }
        } catch {
          @JniRuntime.Exception(_) as je =>
            "fetch error (\{je.domain()}): \{je.message()}"
          @JniRuntime.Missing as je =>
            "fetch error (\{je.domain()}): \{je.message()}"
          e => "fetch error: \{e}"
        }
        @JniRuntime.dispatch_main(fn() {
          match weak_status.get() {
            Some(s) => s.set_text(msg)
            None => ()
          }
        })
      })
    }),
  )

  let list = @AndroidWidget.ListView::new(activity)
  let adapter = @AndroidWidget.base_adapter(
    row_count,
    row_item,
    row_id,
    row_view,
  )
  list.set_adapter(adapter)
  list_view_ref.val = Some(list)

  let wrap = @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  let fill = @AndroidWidget.LinearLayout_LayoutParams::new_float(
    -1, 0, 1.0,
  )
  layout.add_view_layout_params(status, wrap)
  layout.add_view_layout_params(filter, wrap)
  layout.add_view_layout_params(fetch_btn, wrap)
  layout.add_view_layout_params(list, fill)
  activity.set_content_view(layout)
}

///|
fn destroy(_activity : @AndroidApp.Activity) -> Unit {
  for sub in subs.val {
    sub.cancel()
  }
  subs.val = []
  list_view_ref.val = None
  status_ref.val = None
}

///|
fn init {
  @AndroidApp.run_app(on_create=build, on_destroy=destroy)
}
