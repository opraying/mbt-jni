///|
let count : @ref.Ref[Int] = @ref.Ref(0)

///|
let mounted : @ref.Ref[@JniUi.Mount?] = @ref.Ref(None)

///|
fn screen() -> @JniUi.Node {
  @JniUi.column(
    "root",
    [
      @JniUi.text(count.val.to_string(), key="value"),
      @JniUi.button("+", add_one, key="plus"),
    ],
  )
}

///|
fn add_one() -> Unit {
  count.val = count.val + 1
  match mounted.val {
    Some(ui) => ui.rerender(screen())
    None => ()
  }
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("counter")
  mounted.val = Some(@JniUi.mount(activity, screen()))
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
  @JniRuntime.app(@AndroidApp.life(on_create=build, on_destroy=destroy))
}
