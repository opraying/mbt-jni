///|
let life_log : @ref.Ref[String] = @ref.Ref("")

///|
fn remember(name : String) -> (@JniRuntime.JObject) -> Unit {
  fn(_activity) { life_log.val = life_log.val + name + "," }
}

///|
test "lifecycle callbacks run in order and drop the closure" {
  if !@JniHarness.on_device() {
    return
  }
  let before_handles = @JniRuntime.host_handles()
  let before_globals = @JniRuntime.live_globals()
  life_log.val = ""
  @JniRuntime.app(
    @JniRuntime.life(
      remember("create"),
      remember("start"),
      remember("resume"),
      remember("pause"),
      remember("stop"),
      remember("destroy"),
      remember("config"),
      remember("back"),
    ),
  )
  let done = @ref.Ref(0)
  let failed = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    let ctor = @JniRuntime.MemberCell::make(
      b"mbt/runtime/MbtActivity", b"<init>", b"()V", false,
    )
    match ctor.invoke_new(@JniRuntime.Args::make(0)) {
      None => failed.val = 1
      Some(activity) => {
        dispatch(activity, b"dispatchonCreate", b"(Landroid/os/Bundle;)V", true)
        dispatch(activity, b"dispatchonStart", b"()V", false)
        dispatch(activity, b"dispatchonResume", b"()V", false)
        dispatch(activity, b"dispatchonPause", b"()V", false)
        dispatch(activity, b"dispatchonStop", b"()V", false)
        dispatch(activity, b"dispatchonBackPressed", b"()V", false)
        dispatch(activity, b"dispatchonDestroy", b"()V", false)
        @JniRuntime.keepalive(activity)
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 100 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, 0)
  assert_eq(life_log.val, "create,start,resume,pause,stop,back,destroy,")
  assert_eq(@JniRuntime.host_handles(), before_handles + 1)
  assert_true(@JniRuntime.live_globals() <= before_globals + 2)
}

///|
fn dispatch(
  activity : @JniRuntime.JObject,
  name : Bytes,
  sig : Bytes,
  bundle : Bool,
) -> Unit {
  let cell = @JniRuntime.MemberCell::make(
    b"mbt/runtime/MbtActivity", name, sig, false,
  )
  if bundle {
    let args = @JniRuntime.Args::make(1)
    args.set_obj(0, @JniRuntime.null_object())
    cell.invoke_void(activity, args)
  } else {
    cell.invoke_void(activity, @JniRuntime.Args::make(0))
  }
}

///|
let view_calls : @ref.Ref[Int32] = @ref.Ref(0)

///|
test "base adapter getView runs for a 10000-row list" {
  if !@JniHarness.on_device() {
    return
  }
  let before = @JniRuntime.host_handles()
  view_calls.val = 0
  let done = @ref.Ref(0)
  let failed = @ref.Ref(0)
  let rows = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    let activity_m = @JniRuntime.lookup_member(
      b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
      true,
    )
    match activity_m.invoke_static_obj(@JniRuntime.Args::make(0)) {
      None => failed.val = 2
      Some(activity) => {
        let _hold_activity = activity
        match
          @JniRuntime.base_adapter(
            fn() { 10000 },
            fn(index) { @JniRuntime.jstring(index.to_string()) },
            fn(index) { index.to_int64() },
            fn(_index, convert, parent) {
              view_calls.val = view_calls.val + 1
              match convert {
                Some(view) => Some(view)
                None =>
                  match parent {
                    None => None
                    Some(group) => {
                      let ctx_m = @JniRuntime.lookup_member(
                        b"android/view/View", b"getContext", b"()Landroid/content/Context;",
                        false,
                      )
                      match ctx_m.invoke_obj(group, @JniRuntime.Args::make(0)) {
                        None => None
                        Some(ctx) => {
                          let ctor = @JniRuntime.lookup_member(
                            b"android/widget/TextView", b"<init>", b"(Landroid/content/Context;)V",
                            false,
                          )
                          let args = @JniRuntime.Args::make(1)
                          args.set_obj(0, ctx)
                          let made = ctor.invoke_new(args)
                          @JniRuntime.keepalive(ctx)
                          made
                        }
                      }
                    }
                  }
              }
            },
          ) {
          None => failed.val = 3
          Some(adapter) => {
            let count_m = @JniRuntime.lookup_member(
              b"mbt/runtime/MbtAdapter", b"getCount", b"()I", false,
            )
            rows.val = count_m.invoke_i32(adapter, @JniRuntime.Args::make(0))
            let list_ctor = @JniRuntime.lookup_member(
              b"android/widget/ListView", b"<init>", b"(Landroid/content/Context;)V",
              false,
            )
            let list_args = @JniRuntime.Args::make(1)
            list_args.set_obj(0, activity)
            let list_opt = list_ctor.invoke_new(list_args)
            @JniRuntime.keepalive(activity)
            match list_opt {
              None => failed.val = 4
              Some(list) => {
                let set_adapter = @JniRuntime.lookup_member(
                  b"android/widget/ListView", b"setAdapter", b"(Landroid/widget/ListAdapter;)V",
                  false,
                )
                let adapter_args = @JniRuntime.Args::make(1)
                adapter_args.set_obj(0, adapter)
                set_adapter.invoke_void(list, adapter_args)
                @JniRuntime.keepalive(adapter)
                let set_content = @JniRuntime.lookup_member(
                  b"android/app/Activity", b"setContentView", b"(Landroid/view/View;)V",
                  false,
                )
                let content_args = @JniRuntime.Args::make(1)
                content_args.set_obj(0, list)
                set_content.invoke_void(activity, content_args)
                @JniRuntime.keepalive(list)
                let get_view = @JniRuntime.lookup_member(
                  b"mbt/runtime/MbtAdapter", b"getView", b"(ILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;",
                  false,
                )
                let view_args = @JniRuntime.Args::make(3)
                view_args.set_i32(0, 3)
                view_args.set_obj(1, @JniRuntime.null_object())
                view_args.set_obj(2, list)
                ignore(get_view.invoke_obj(adapter, view_args))
                @JniRuntime.keepalive(list)
                let scroll = @JniRuntime.lookup_member(
                  b"android/widget/AbsListView", b"setSelection", b"(I)V", false,
                )
                let scroll_args = @JniRuntime.Args::make(1)
                scroll_args.set_i32(0, 9000)
                scroll.invoke_void(list, scroll_args)
                @JniRuntime.keepalive(activity)
                @JniRuntime.keepalive(list)
                @JniRuntime.release_adapter(adapter)
              }
            }
          }
        }
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 100 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, 0)
  assert_eq(rows.val, 10000)
  assert_true(view_calls.val > 0)
  assert_eq(@JniRuntime.host_handles(), before)
  println("getView calls=" + view_calls.val.to_string())
}

///|
test "fast native transition versus a plain native" {
  if !@JniHarness.on_device() {
    return
  }
  let bench = @JniRuntime.MemberCell::make(
    b"mbt/runtime/MbtBench", b"bench", b"(IZ)I", true,
  )
  let plain = @JniRuntime.mono_ns()
  let plain_args = bench.borrow_args(2)
  plain_args.set_i32(0, 100000)
  plain_args.set_bool(1, false)
  let plain_sum = bench.invoke_static_i32(plain_args)
  bench.release_args()
  let plain_ns = @JniRuntime.mono_ns() - plain
  let fast = @JniRuntime.mono_ns()
  let fast_args = bench.borrow_args(2)
  fast_args.set_i32(0, 100000)
  fast_args.set_bool(1, true)
  let fast_sum = bench.invoke_static_i32(fast_args)
  bench.release_args()
  let fast_ns = @JniRuntime.mono_ns() - fast
  assert_eq(plain_sum, 700000)
  assert_eq(fast_sum, 700000)
  println(
    "fastnative plain ns/call=" +
    (plain_ns / 100000L).to_string() +
    " fast ns/call=" +
    (fast_ns / 100000L).to_string(),
  )
}

///|
test "MbtActivity back interception, config, new callbacks, and >32 adapters" {
  if !@JniHarness.on_device() {
    return
  }
  let events = @ref.Ref("")
  let cfg_ok = @ref.Ref(false)
  let trim_got = @ref.Ref(0)
  let focus_got = @ref.Ref(false)
  let key_consumed = @ref.Ref(false)
  @JniRuntime.app(
    @JniRuntime.life(
      fn(_) {  },
      fn(_) {  },
      fn(_) {  },
      fn(_) {  },
      fn(_) {  },
      fn(_) {  },
      fn(_) { events.val = events.val + "cfg_legacy," },
      fn(_) { events.val = events.val + "back_legacy," },
      on_back_pressed_handled=fn(_) {
        events.val = events.val + "back_handled,"
        true
      },
      on_configuration_changed_with=fn(_act, cfg) {
        ignore(cfg)
        cfg_ok.val = true
        events.val = events.val + "cfg_with,"
      },
      on_trim_memory=fn(_act, level) {
        trim_got.val = level
        events.val = events.val + "trim,"
      },
      on_window_focus_changed=fn(_act, has_focus) {
        focus_got.val = has_focus
        events.val = events.val + "focus,"
      },
      on_low_memory=fn(_) { events.val = events.val + "low_mem," },
      on_restart=fn(_) { events.val = events.val + "restart," },
      on_key_down=fn(_act, code, _ev) {
        if code == 42 {
          key_consumed.val = true
          true
        } else {
          false
        }
      },
      dispatch_key_event=fn(_act, _ev) {
        events.val = events.val + "dispatch_key,"
        true
      },
    ),
  )
  let done = @ref.Ref(0)
  let failed = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    let ctor = @JniRuntime.MemberCell::make(
      b"mbt/runtime/MbtActivity", b"<init>", b"()V", false,
    )
    match ctor.invoke_new(@JniRuntime.Args::make(0)) {
      None => failed.val = 1
      Some(activity) => {
        // Calling onBackPressed() directly MUST return cleanly because
        // on_back_pressed_handled returned true and skipped super.onBackPressed().
        let back_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"onBackPressed", b"()V", false,
        )
        back_m.invoke_void(activity, @JniRuntime.Args::make(0))
        // Configuration change passes Configuration
        let cfg_ctor = @JniRuntime.MemberCell::make(
          b"android/content/res/Configuration", b"<init>", b"()V", false,
        )
        let cfg_obj = cfg_ctor.invoke_new(@JniRuntime.Args::make(0)).unwrap()
        let cfg_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"dispatchonConfigurationChanged", b"(Landroid/content/res/Configuration;)V",
          false,
        )
        let ca = cfg_m.borrow_args(1)
        ca.set_obj(0, cfg_obj)
        cfg_m.invoke_void(activity, ca)
        @JniRuntime.keepalive(cfg_obj)
        cfg_m.release_args()
        // onTrimMemory / onWindowFocusChanged / onLowMemory / onRestart
        let trim_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"dispatchonTrimMemory", b"(I)V", false,
        )
        let ta = trim_m.borrow_args(1)
        ta.set_i32(0, 80)
        trim_m.invoke_void(activity, ta)
        trim_m.release_args()
        let foc_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"dispatchonWindowFocusChanged", b"(Z)V", false,
        )
        let fa = foc_m.borrow_args(1)
        fa.set_bool(0, true)
        foc_m.invoke_void(activity, fa)
        foc_m.release_args()
        dispatch(activity, b"dispatchonLowMemory", b"()V", false)
        dispatch(activity, b"dispatchonRestart", b"()V", false)
        // onKeyDown / dispatchKeyEvent with real KeyEvent
        let ke_ctor = @JniRuntime.MemberCell::make(
          b"android/view/KeyEvent", b"<init>", b"(II)V", false,
        )
        let kea = ke_ctor.borrow_args(2)
        kea.set_i32(0, 0)
        kea.set_i32(1, 42)
        let ke = ke_ctor.invoke_new(kea).unwrap()
        ke_ctor.release_args()
        let kd_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"onKeyDown", b"(ILandroid/view/KeyEvent;)Z",
          false,
        )
        let kda = kd_m.borrow_args(2)
        kda.set_i32(0, 42)
        kda.set_obj(1, ke)
        if !kd_m.invoke_bool(activity, kda) {
          failed.val = 10
        }
        @JniRuntime.keepalive(ke)
        kd_m.release_args()
        let dke_m = @JniRuntime.MemberCell::make(
          b"mbt/runtime/MbtActivity", b"dispatchKeyEvent", b"(Landroid/view/KeyEvent;)Z",
          false,
        )
        let dka = dke_m.borrow_args(1)
        dka.set_obj(0, ke)
        if !dke_m.invoke_bool(activity, dka) {
          failed.val = 11
        }
        @JniRuntime.keepalive(ke)
        dke_m.release_args()
        @JniRuntime.keepalive(activity)
      }
    }
    // Growable adapter table: >32 adapters alive simultaneously + nested creation inside callback.
    let before_h = @JniRuntime.host_handles()
    let adapters : Array[@JniRuntime.JObject] = []
    let count_m = @JniRuntime.lookup_member(
      b"mbt/runtime/MbtAdapter", b"getCount", b"()I", false,
    )
    for i in 0..<45 {
      let n = i + 100
      match
        @JniRuntime.base_adapter(
          fn() {
            if n == 100 {
              match
                @JniRuntime.base_adapter(
                  fn() { 999 },
                  fn(_) { None },
                  fn(_) { 0L },
                  fn(_, _, _) { None },
                ) {
                Some(nested_ad) => {
                  if count_m.invoke_i32(nested_ad, @JniRuntime.Args::make(0)) !=
                    999 {
                    failed.val = 4
                  }
                  @JniRuntime.release_adapter(nested_ad)
                }
                None => failed.val = 2
              }
            }
            n
          },
          fn(_) { None },
          fn(_) { 0L },
          fn(_, _, _) { None },
        ) {
        Some(ad) => adapters.push(ad)
        None => failed.val = 3
      }
    }
    if adapters.length() != 45 ||
      count_m.invoke_i32(adapters[0], @JniRuntime.Args::make(0)) != 100 ||
      count_m.invoke_i32(adapters[44], @JniRuntime.Args::make(0)) != 144 {
      failed.val = 5
    }
    for ad in adapters {
      @JniRuntime.release_adapter(ad)
    }
    if @JniRuntime.host_handles() != before_h {
      failed.val = 6
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 100 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, 0)
  assert_true(cfg_ok.val)
  assert_eq(trim_got.val, 80)
  assert_true(focus_got.val)
  assert_true(key_consumed.val)
  assert_eq(
    events.val,
    "back_legacy,back_handled,cfg_legacy,cfg_with,trim,focus,low_mem,restart,dispatch_key,",
  )
}

///|
test "device: MbtApplication lifecycle hooks and MbtHandler bootstrap idempotence" {
  if !@JniHarness.on_device() {
    return
  }
  let app_events = @ref.Ref("")
  let trim_level = @ref.Ref(0)
  let cfg_seen = @ref.Ref(false)
  @JniRuntime.on_application(
    on_attach_base_context=fn(_app) {
      app_events.val = app_events.val + "attach,"
    },
    on_create=fn(_app) { app_events.val = app_events.val + "create," },
    on_trim_memory=fn(_app, level) {
      trim_level.val = level
      app_events.val = app_events.val + "trim,"
    },
    on_low_memory=fn(_app) { app_events.val = app_events.val + "low," },
    on_configuration_changed=fn(_app, cfg) {
      ignore(cfg)
      cfg_seen.val = true
      app_events.val = app_events.val + "cfg,"
    },
  )
  let done = @ref.Ref(0)
  let failed = @ref.Ref(0)
  @JniRuntime.dispatch_main(fn() {
    let app_ctor = @JniRuntime.MemberCell::make(
      b"mbt/runtime/MbtApplication", b"<init>", b"()V", false,
    )
    match app_ctor.invoke_new(@JniRuntime.Args::make(0)) {
      None => failed.val = 1
      Some(app_obj) => {
        let activity_m = @JniRuntime.lookup_member(
          b"research/mbt/testharness/Probe", b"activity", b"()Landroid/app/Activity;",
          true,
        )
        match activity_m.invoke_static_obj(@JniRuntime.Args::make(0)) {
          None => failed.val = 2
          Some(act) => {
            let attach_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtApplication", b"attachBaseContext", b"(Landroid/content/Context;)V",
              false,
            )
            let aa = attach_m.borrow_args(1)
            aa.set_obj(0, act)
            attach_m.invoke_void(app_obj, aa)
            @JniRuntime.keepalive(act)
            attach_m.release_args()

            let create_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtApplication", b"onCreate", b"()V", false,
            )
            create_m.invoke_void(app_obj, @JniRuntime.Args::make(0))

            let trim_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtApplication", b"onTrimMemory", b"(I)V", false,
            )
            let ta = trim_m.borrow_args(1)
            ta.set_i32(0, 60)
            trim_m.invoke_void(app_obj, ta)
            trim_m.release_args()

            let low_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtApplication", b"onLowMemory", b"()V", false,
            )
            low_m.invoke_void(app_obj, @JniRuntime.Args::make(0))

            let cfg_ctor = @JniRuntime.MemberCell::make(
              b"android/content/res/Configuration", b"<init>", b"()V", false,
            )
            let cfg_obj = cfg_ctor
              .invoke_new(@JniRuntime.Args::make(0))
              .unwrap()
            let cfg_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtApplication", b"onConfigurationChanged", b"(Landroid/content/res/Configuration;)V",
              false,
            )
            let ca = cfg_m.borrow_args(1)
            ca.set_obj(0, cfg_obj)
            cfg_m.invoke_void(app_obj, ca)
            @JniRuntime.keepalive(cfg_obj)
            cfg_m.release_args()

            // Verify MbtHandler.ensureLoaded & bootstrap idempotence under CheckJNI.
            let ensure_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtHandler", b"ensureLoaded", b"(Ljava/lang/String;)V",
              true,
            )
            let lib = @JniRuntime.jstring("mbt_device").unwrap()
            let ea = ensure_m.borrow_args(1)
            ea.set_obj(0, lib)
            ensure_m.invoke_static_void(ea)
            @JniRuntime.keepalive(lib)
            ensure_m.release_args()

            let boot_m = @JniRuntime.MemberCell::make(
              b"mbt/runtime/MbtHandler", b"bootstrap", b"(Ljava/lang/Object;)V",
              true,
            )
            let ba = boot_m.borrow_args(1)
            ba.set_obj(0, app_obj)
            boot_m.invoke_static_void(ba)
            boot_m.invoke_static_void(ba)
            @JniRuntime.keepalive(app_obj)
            boot_m.release_args()
          }
        }
      }
    }
    done.val = 1
  })
  let mut spins = 0
  while done.val == 0 && spins < 100 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_eq(failed.val, 0)
  assert_eq(trim_level.val, 60)
  assert_true(cfg_seen.val)
  assert_eq(app_events.val, "attach,create,trim,low,cfg,")
}
