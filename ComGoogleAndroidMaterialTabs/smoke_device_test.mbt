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
/// A MoonBit `TabLayout.OnTabSelectedListener` (three callbacks).
priv struct TabLog {
  events : Array[String]
}

///|
fn tab_label(tab : @ComGoogleAndroidMaterialTabs.TabLayout_Tab?) -> String {
  match tab {
    Some(t) =>
      match t.text() {
        Some(text) => text.to_string_() + "@" + t.position().to_string()
        None => "?"
      }
    None => "null"
  }
}

///|
impl @ComGoogleAndroidMaterialTabs.TabLayout_OnTabSelectedListenerImpl for TabLog with fn on_tab_selected(
  self,
  _host,
  tab,
) {
  self.events.push("selected " + tab_label(tab))
}

///|
impl @ComGoogleAndroidMaterialTabs.TabLayout_OnTabSelectedListenerImpl for TabLog with fn on_tab_unselected(
  self,
  _host,
  tab,
) {
  self.events.push("unselected " + tab_label(tab))
}

///|
impl @ComGoogleAndroidMaterialTabs.TabLayout_OnTabSelectedListenerImpl for TabLog with fn on_tab_reselected(
  self,
  _host,
  tab,
) {
  self.events.push("reselected " + tab_label(tab))
}

///|
/// port-status: smoke
test "TabLayout reports selection to a MoonBit listener" {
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
  let log = TabLog::{ events: [], }
  let count : Ref[Int32] = { val: 0, }
  let position : Ref[Int32] = { val: -1, }
  let ok = on_main(fn() raise {
    let tabs = @ComGoogleAndroidMaterialTabs.TabLayout::new(activity)
    for label in ["One", "Two", "Three"] {
      tabs.add_tab(tabs.new_tab().set_text(label))
    }
    tabs.add_on_tab_selected_listener(
      Some(
        @ComGoogleAndroidMaterialTabs.TabLayout_OnTabSelectedListener::from_impl(
          log,
        ),
      ),
    )
    count.val = tabs.tab_count()
    match tabs.get_tab_at(2) {
      Some(tab) => {
        tab.select()
        tab.select()
      }
      None => raise @JniRuntime.JniError::Missing
    }
    position.val = tabs.selected_tab_position()
  })
  assert_true(ok)
  assert_eq(count.val, 3)
  assert_eq(position.val, 2)
  assert_eq(log.events, [
    "unselected One@0", "selected Three@2", "reselected Three@2",
  ])
}
