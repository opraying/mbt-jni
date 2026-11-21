///|
let life_log : @ref.Ref[String] = @ref.Ref("")

///|
fn remember(name : String) -> (@JniRuntime.JObject) -> Unit {
  fn(_activity) {
    life_log.val = life_log.val + name + ","
  }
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
  @JniRuntime.run_on_main(fn() {
    let ctor = @JniRuntime.MemberCell::make(
      b"mbt/runtime/MbtActivity",
      b"<init>",
      b"()V",
      false,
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
    b"mbt/runtime/MbtActivity",
    name,
    sig,
    false,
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
let view_calls : @ref.Ref[Int] = @ref.Ref(0)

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
  @JniRuntime.run_on_main(fn() {
    let activity_m = @JniRuntime.lookup_member(
      b"research/mbt/testharness/Probe",
      b"activity",
      b"()Landroid/app/Activity;",
      true,
    )
    match activity_m.invoke_static_obj(@JniRuntime.Args::make(0)) {
      None => failed.val = 2
      Some(activity) => {
        let _hold_activity = activity
        match @JniRuntime.base_adapter(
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
                      b"android/view/View",
                      b"getContext",
                      b"()Landroid/content/Context;",
                      false,
                    )
                    match ctx_m.invoke_obj(group, @JniRuntime.Args::make(0)) {
                      None => None
                      Some(ctx) => {
                        let ctor = @JniRuntime.lookup_member(
                          b"android/widget/TextView",
                          b"<init>",
                          b"(Landroid/content/Context;)V",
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
              b"mbt/runtime/MbtAdapter",
              b"getCount",
              b"()I",
              false,
            )
            rows.val = count_m.invoke_i32(adapter, @JniRuntime.Args::make(0))
            let list_ctor = @JniRuntime.lookup_member(
              b"android/widget/ListView",
              b"<init>",
              b"(Landroid/content/Context;)V",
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
                  b"android/widget/ListView",
                  b"setAdapter",
                  b"(Landroid/widget/ListAdapter;)V",
                  false,
                )
                let adapter_args = @JniRuntime.Args::make(1)
                adapter_args.set_obj(0, adapter)
                set_adapter.invoke_void(list, adapter_args)
                @JniRuntime.keepalive(adapter)
                let set_content = @JniRuntime.lookup_member(
                  b"android/app/Activity",
                  b"setContentView",
                  b"(Landroid/view/View;)V",
                  false,
                )
                let content_args = @JniRuntime.Args::make(1)
                content_args.set_obj(0, list)
                set_content.invoke_void(activity, content_args)
                @JniRuntime.keepalive(list)
                let get_view = @JniRuntime.lookup_member(
                  b"mbt/runtime/MbtAdapter",
                  b"getView",
                  b"(ILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;",
                  false,
                )
                let view_args = @JniRuntime.Args::make(3)
                view_args.set_i32(0, 3)
                view_args.set_obj(1, @JniRuntime.null_object())
                view_args.set_obj(2, list)
                ignore(get_view.invoke_obj(adapter, view_args))
                @JniRuntime.keepalive(list)
                let scroll = @JniRuntime.lookup_member(
                  b"android/widget/AbsListView",
                  b"setSelection",
                  b"(I)V",
                  false,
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
    b"mbt/runtime/MbtBench",
    b"bench",
    b"(IZ)I",
    true,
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
