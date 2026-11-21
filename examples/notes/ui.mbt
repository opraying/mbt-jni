///|
let items : @ref.Ref[Array[String]] = @ref.Ref([])

///|
let draft : @ref.Ref[String] = @ref.Ref("")

///|
let host : @ref.Ref[@AndroidApp.Activity?] = @ref.Ref(None)

///|
let mounted : @ref.Ref[@JniUi.Mount?] = @ref.Ref(None)

///|
fn screen() -> @JniUi.Node {
  let rows = items.val
  @JniUi.column(
    "root",
    [
      @JniUi.edit(draft.val, fn(text) { draft.val = text }, key="draft"),
      @JniUi.row(
        "actions",
        [
          @JniUi.button("add", add_note, key="add"),
          @JniUi.button("share", share_note, key="share"),
        ],
      ),
      @JniUi.list(
        rows.length(),
        fn(i) { i.to_string() },
        fn(i) { @JniUi.text(rows[i]) },
        key_name="notes",
      ),
    ],
  )
}

///|
fn rerender() -> Unit {
  match mounted.val {
    Some(ui) => ui.rerender(screen())
    None => ()
  }
}

///|
fn add_note() -> Unit {
  let line = draft.val
  if line == "" {
    return
  }
  items.val.push(line)
  draft.val = ""
  rerender()
}

///|
fn share_note() -> Unit {
  match host.val {
    None => ()
    Some(activity) => {
      let body = joined()
      let send = @AndroidContent.Intent::new_string(@AndroidContent.Intent_ACTION_SEND)
      ignore(send.set_type(Some("text/plain")))
      ignore(send.put_extra_string(@AndroidContent.Intent_EXTRA_TEXT, Some(body)))
      match @AndroidContent.Intent::create_chooser(send, "notes") {
        Some(chooser) => activity.start_activity(chooser)
        None => ()
      }
    }
  }
}

///|
fn joined() -> String {
  let rows = items.val
  let mut out = ""
  let mut i = 0
  while i < rows.length() {
    if i > 0 {
      out = out + "\n"
    }
    out = out + rows[i]
    i = i + 1
  }
  out
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  host.val = Some(activity)
  activity.set_title("notes")
  let ui = @JniUi.mount(activity, screen())
  mounted.val = Some(ui)
}

///|
fn destroy(_activity : @AndroidApp.Activity) -> Unit {
  match mounted.val {
    Some(ui) => ui.unmount()
    None => ()
  }
  mounted.val = None
}

///|
fn init {
  @JniUi.saved_string("draft", draft)
  @JniRuntime.app(@AndroidApp.life(on_create=build, on_destroy=destroy))
}
