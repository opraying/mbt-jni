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
/// A MoonBit `NavigationBarView.OnItemSelectedListener`: refuses "Locked".
priv struct Picks {
  ids : Array[Int32]
}

///|
impl @ComGoogleAndroidMaterialNavigation.NavigationBarView_OnItemSelectedListenerImpl for Picks with fn on_navigation_item_selected(
  self,
  _host,
  item,
) {
  self.ids.push(item.item_id())
  item.item_id() != 103
}

///|
/// port-status: smoke
test "BottomNavigationView selects items through a MoonBit listener" {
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
  let picks = Picks::{ ids: [], }
  let selected : Array[Int32] = []
  let max : Ref[Int32] = { val: 0, }
  let ok = on_main(fn() raise {
    let nav = @ComGoogleAndroidMaterialBottomnavigation.BottomNavigationView::new(
      activity,
    )
    let menu = nav.menu()
    ignore(menu.add_int_int_int_char_sequence(0, 101, 0, "Home"))
    ignore(menu.add_int_int_int_char_sequence(0, 102, 1, "Search"))
    ignore(menu.add_int_int_int_char_sequence(0, 103, 2, "Locked"))
    nav.set_on_item_selected_listener(
      Some(
        @ComGoogleAndroidMaterialNavigation.NavigationBarView_OnItemSelectedListener::from_impl(
          picks,
        ),
      ),
    )
    max.val = nav.max_item_count()
    selected.push(nav.selected_item_id())
    nav.set_selected_item_id(102)
    selected.push(nav.selected_item_id())
    // The listener returns false: the selection stays on 102.
    nav.set_selected_item_id(103)
    selected.push(nav.selected_item_id())
  })
  assert_true(ok)
  assert_true(max.val >= 5)
  assert_eq(picks.ids, [102, 103])
  assert_eq(selected, [101, 102, 102])
}
