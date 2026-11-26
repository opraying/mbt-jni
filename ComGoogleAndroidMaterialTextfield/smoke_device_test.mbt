///|
fn harness_activity() -> @AndroidApp.Activity? {
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
    true,
  )
  match target.invoke_static_obj(@JniRuntime.Args::make(0)) {
    None => None
    Some(obj) => Some(@AndroidApp.Activity::from_jobject(obj))
  }
}

///|
/// The AppCompat host: the manifest names the generated stub
/// `mbt.sub.androidx.appcompat.app.AppCompatActivity`; its lifecycle hooks
/// are implemented here in MoonBit.
priv struct AxHost {
  resumed : Ref[Bool]
}

///|
impl @AndroidxAppcompatApp.AppCompatActivityImpl for AxHost with fn on_resume(
  self,
  host,
) {
  ax_current.val = Some(@JniRuntime.JWeak::new(host.as_jobject()))
  self.resumed.val = true
}

///|
let ax_current : Ref[@JniRuntime.JWeak?] = { val: None, }

///|
let ax_resumed : Ref[Bool] = { val: false, }

///|
let ax_started : Ref[Bool] = { val: false, }

///|
/// Start the host on first use and wait (off the main thread) until resumed.
fn ax_host() -> @AndroidxAppcompatApp.AppCompatActivity? raise {
  if !ax_started.val {
    ax_started.val = true
    @AndroidxAppcompatApp.AppCompatActivity::register_impl_factory(_ => {
      (
        AxHost::{ resumed: ax_resumed, } :
        &@AndroidxAppcompatApp.AppCompatActivityImpl)
    })
    let from = match harness_activity() {
      None => return None
      Some(a) => a
    }
    let class_ = match
      from
      .class_loader()
      .load_class(@AndroidxAppcompatApp.AppCompatActivity::impl_class_name()) {
      None => return None
      Some(c) => c
    }
    from.start_activity(@AndroidContent.Intent::new_context_class(from, class_))
  }
  let mut spins = 0
  while !ax_resumed.val && spins < 1000 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  match ax_current.val {
    None => None
    Some(weak) =>
      match weak.upgrade() {
        None => None
        Some(obj) =>
          Some(@AndroidxAppcompatApp.AppCompatActivity::from_jobject(obj))
      }
  }
}

///|
/// Run `body` on the main looper and wait for it (views and lifecycle
/// state are main-thread only). A raise in `body` fails the test.
fn on_main(body : () -> Unit raise) -> Bool raise {
  let done : Ref[Bool] = { val: false, }
  let failed : Ref[String] = { val: "", }
  @JniRuntime.dispatch_main(fn() {
    body() catch {
      e => failed.val = e.to_string()
    }
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, "")
  done.val
}

///|
/// port-status: smoke
test "TextInputLayout wraps a TextInputEditText with hint and error" {
  if !@JniHarness.on_device() {
    return
  }
  let activity = match ax_host() {
    None => {
      assert_true(false)
      return
    }
    Some(a) => a
  }
  let seen : Array[String] = []
  let error_on : Ref[Bool] = { val: false, }
  let ok = on_main(fn() {
    let layout = @ComGoogleAndroidMaterialTextfield.TextInputLayout::new(
      activity,
    )
    let edit = @ComGoogleAndroidMaterialTextfield.TextInputEditText::new(
      activity,
    )
    layout.add_view(edit)
    layout.set_hint("Name")
    edit.set_text("Ada")
    let chars = fn(c : @JavaLang.CharSequence?) {
      match c {
        Some(t) => t.to_string_()
        None => "null"
      }
    }
    seen.push(chars(layout.hint()))
    seen.push(
      match layout.edit_text() {
        Some(e) => chars(e.text().map(t => t.as_char_sequence()))
        None => "no edit text"
      },
    )
    layout.set_error_enabled(true)
    layout.set_error("Required")
    error_on.val = layout.is_error_enabled()
    seen.push(chars(layout.error()))
    layout.set_helper_text("As on your passport")
    seen.push(chars(layout.helper_text()))
  })
  assert_true(ok)
  assert_eq(seen, ["Name", "Ada", "Required", "As on your passport"])
  assert_true(error_on.val)
}
