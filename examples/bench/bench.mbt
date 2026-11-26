///|
/// Runtime overhead microbenchmark (BUILD.md "Runtime overhead"). Each line
/// is "<label> <ns per op>" (one decimal), the best of three timed runs of
/// `iters` operations. Run with CheckJNI off
/// (scripts/android-bench.sh) for numbers; apk-smoke runs it short with
/// CheckJNI on as a crash test.
fn per_op(iters : Int32, body : (Int32) -> Unit) -> Int64 {
  // One untimed run, so ART has JIT-compiled the Java side.
  body(iters)
  let mut best = 9223372036854775807L
  let mut round = 0
  while round < 3 {
    let start = @JniRuntime.mono_ns()
    body(iters)
    let took = @JniRuntime.mono_ns() - start
    if took < best {
      best = took
    }
    round = round + 1
  }
  best * 10L / iters.to_int64()
}

///|
fn fmt(tenths : Int64) -> String {
  (tenths / 10L).to_string() + "." + (tenths % 10L).to_string()
}

///|
priv struct Report {
  out : StringBuilder
}

///|
fn Report::ns(self : Report, label : String, tenths : Int64) -> Unit {
  self.out.write_string(label + " " + fmt(tenths) + "\n")
}

///|
fn Report::raw(self : Report, label : String, value : String) -> Unit {
  self.out.write_string(label + " " + value + "\n")
}

///|
fn cell(name : Bytes, sig : Bytes, is_static : Bool) -> @JniRuntime.MemberCell {
  @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe", name, sig, is_static,
  )
}

///|
/// Java loops that call back into MoonBit return their own elapsed ns.
fn java_loop(
  name : Bytes,
  sig : Bytes,
  target : @JniRuntime.JObject,
  iters : Int32,
) -> Int64 {
  let loop_cell = cell(name, sig, true)
  let mut best = 9223372036854775807L
  let mut round = 0
  while round < 4 {
    let args = loop_cell.borrow_args(2)
    args.set_obj(0, target)
    args.set_i32(1, iters)
    let took = loop_cell.invoke_static_i64(args)
    loop_cell.release_args()
    if round > 0 && took < best {
      best = took
    }
    round = round + 1
  }
  @JniRuntime.keepalive(target)
  best * 10L / iters.to_int64()
}

///|
priv struct Clicks {
  mut n : Int32
}

///|
impl @AndroidView.View_OnClickListenerImpl for Clicks with fn on_click(
  self,
  _l,
  _v,
) {
  self.n = self.n + 1
}

///|
fn downcalls(r : Report, iters : Int32, suffix : String) -> Unit {
  let value = cell(b"value", b"()I", true)
  let empty = @JniRuntime.Args::make(0)
  r.ns(
    "call.static ()I" + suffix,
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(value.invoke_static_i32(empty))
        i = i + 1
      }
    }),
  )
}

///|
#export_name("jni_mbt_bench")
pub fn run(iters : Int32) -> String {
  let r : Report = { out: StringBuilder(), }
  let empty = @JniRuntime.Args::make(0)
  r.raw("iters", iters.to_string())
  r.ns(
    "ffi.empty_extern",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        @JniRuntime.ffi_nop()
        i = i + 1
      }
    }),
  )
  // Downcalls with no callback alive: the GIL is not taken.
  downcalls(r, iters, "")
  let recv = match
    cell(b"box", b"()Lresearch/mbt/bench/Probe;", true).invoke_static_obj(empty) {
    Some(o) => o
    None => return "probe missing\n"
  }
  let sub = match
    cell(b"sub", b"()Lresearch/mbt/bench/Probe;", true).invoke_static_obj(empty) {
    Some(o) => o
    None => return "probe sub missing\n"
  }
  let fin = cell(b"fin", b"()I", false)
  r.ns(
    "call.instance_final ()I",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(fin.invoke_i32(recv, empty))
        i = i + 1
      }
    }),
  )
  let virt = cell(b"virt", b"()I", false)
  r.ns(
    "call.virtual_override ()I",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(virt.invoke_i32(sub, empty))
        i = i + 1
      }
    }),
  )
  let iface = @JniRuntime.MemberCell::make(
    b"java/util/function/IntSupplier", b"getAsInt", b"()I", false,
  )
  r.ns(
    "call.interface ()I",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(iface.invoke_i32(recv, empty))
        i = i + 1
      }
    }),
  )
  let set_i = cell(b"set", b"(I)V", false)
  r.ns(
    "call.args_reuse (I)V",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        let args = set_i.borrow_args(1)
        args.set_i32(0, i)
        set_i.invoke_void(recv, args)
        set_i.release_args()
        i = i + 1
      }
    }),
  )
  r.ns(
    "call.args_alloc (I)V",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        let args = @JniRuntime.Args::make(1)
        args.set_i32(0, i)
        set_i.invoke_void(recv, args)
        i = i + 1
      }
    }),
  )
  let prims = cell(b"prims", b"(IJDF)I", true)
  r.ns(
    "call.prims (IJDF)I",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        let args = prims.borrow_args(4)
        args.set_i32(0, i)
        args.set_i64(1, 2L)
        args.set_f64(2, 3.0)
        args.set_f32(3, (4.0 : Float))
        ignore(prims.invoke_static_i32(args))
        prims.release_args()
        i = i + 1
      }
    }),
  )
  let set_o = cell(b"setObj", b"(Ljava/lang/Object;)V", false)
  r.ns(
    "call.object_arg (Object)V",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        let args = set_o.borrow_args(1)
        args.set_obj(0, recv)
        set_o.invoke_void(recv, args)
        set_o.release_args()
        i = i + 1
      }
    }),
  )
  @JniRuntime.keepalive(recv)
  let probe_obj = @JavaLang.Object::from_jobject(recv)
  r.ns(
    "call.generated Object.hashCode",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(probe_obj.hash_code())
        i = i + 1
      }
    }),
  )
  // Object returns: every result is a global ref in a GC-tracked external
  // object, released by its finalizer when the MoonBit value dies.
  let self_cell = cell(b"self", b"()Lresearch/mbt/bench/Probe;", true)
  let globals_before = @JniRuntime.live_globals()
  let mut peak = globals_before
  r.ns(
    "ref.object_return ()Object",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        match self_cell.invoke_static_obj(empty) {
          Some(o) => {
            let live = @JniRuntime.live_globals()
            if live > peak {
              peak = live
            }
            ignore(o)
          }
          None => ()
        }
        i = i + 1
      }
    }),
  )
  r.raw("ref.peak_extra_globals", (peak - globals_before).to_string())
  r.raw(
    "ref.leaked_globals",
    (@JniRuntime.live_globals() - globals_before).to_string(),
  )
  r.ns(
    "ref.object_return_in_local_frame",
    per_op(iters / 10, n => {
      let mut i = 0
      while i < n {
        @JniRuntime.with_local_frame(4, fn() {
          ignore(self_cell.invoke_static_local(empty))
        }) catch {
          _ => ()
        }
        i = i + 1
      }
    }),
  )
  r.ns(
    "ref.weak_new_upgrade",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(@JniRuntime.JWeak::new(recv).upgrade())
        i = i + 1
      }
    }),
  )
  // Strings, both directions, 16 and 1024 UTF-16 units.
  let s16 = "0123456789abcdef"
  let sb = StringBuilder()
  for _ in 0..<64 {
    sb.write_string(s16)
  }
  let s1k = sb.to_string()
  r.ns(
    "str.to_java 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(@JniRuntime.jstring(s16))
        i = i + 1
      }
    }),
  )
  r.ns(
    "str.to_java 1024",
    per_op(iters / 10, n => {
      let mut i = 0
      while i < n {
        ignore(@JniRuntime.jstring(s1k))
        i = i + 1
      }
    }),
  )
  let j16 = @JniRuntime.jstring(s16).unwrap()
  let j1k = @JniRuntime.jstring(s1k).unwrap()
  r.ns(
    "str.from_java 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(j16.as_string())
        i = i + 1
      }
    }),
  )
  r.ns(
    "str.from_java 1024",
    per_op(iters / 10, n => {
      let mut i = 0
      while i < n {
        ignore(j1k.as_string())
        i = i + 1
      }
    }),
  )
  let set_s = cell(b"setText", b"(Ljava/lang/String;)V", false)
  r.ns(
    "str.arg_convert (String)V 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        match @JniRuntime.jstring(s16) {
          Some(js) => {
            let args = set_s.borrow_args(1)
            args.set_obj(0, js)
            set_s.invoke_void(recv, args)
            set_s.release_args()
            @JniRuntime.keepalive(js)
          }
          None => ()
        }
        i = i + 1
      }
    }),
  )
  r.ns(
    "str.arg_local (String)V 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        let args = set_s.borrow_args(1)
        args.set_string(0, s16)
        set_s.invoke_void(recv, args)
        args.drop_locals()
        set_s.release_args()
        i = i + 1
      }
    }),
  )
  let text16 = cell(b"text16", b"()Ljava/lang/String;", true)
  r.ns(
    "str.return_jobject ()String 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        match text16.invoke_static_obj(empty) {
          Some(o) => ignore(o.as_string())
          None => ()
        }
        i = i + 1
      }
    }),
  )
  r.ns(
    "str.return_local ()String 16",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(text16.invoke_static_string(empty))
        i = i + 1
      }
    }),
  )
  // The same through generated bindings (String parameter / String return).
  r.ns(
    "gen.Integer.parseInt (String)I",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(@JavaLang.Integer::parse_int("12345"))
        i = i + 1
      }
    }),
  )
  r.ns(
    "gen.Integer.toString (I)String",
    per_op(iters, n => {
      let mut i = 0
      while i < n {
        ignore(@JavaLang.Integer::to_string_int(i % 100))
        i = i + 1
      }
    }),
  )
  // Upcalls: Java loops calling into MoonBit. A live callback is a GIL
  // source, so from here on downcalls release and retake the GIL.
  let java_runnable = cell(b"javaRunnable", b"()Ljava/lang/Runnable;", true)
    .invoke_static_obj(empty)
    .unwrap()
  r.ns(
    "upcall.java_baseline Runnable.run",
    java_loop(
      b"loopRunnable", b"(Ljava/lang/Runnable;I)J", java_runnable, iters,
    ),
  )
  let count = @ref.Ref(0)
  let proxy = @JniRuntime.runnable(fn() { count.val = count.val + 1 }) catch {
    _ => return r.out.to_string() + "runnable failed\n"
  }
  r.ns(
    "upcall.proxy Runnable.run",
    java_loop(b"loopRunnable", b"(Ljava/lang/Runnable;I)J", proxy, iters / 10),
  )
  let clicks : Clicks = { n: 0, }
  let stub = @AndroidView.View_OnClickListener::from_impl(clicks) catch {
    _ => return r.out.to_string() + "stub failed\n"
  }
  r.ns(
    "upcall.stub OnClickListener.onClick",
    java_loop(
      b"loopClick",
      b"(Landroid/view/View$OnClickListener;I)J",
      stub.as_jobject(),
      iters / 10,
    ),
  )
  let adapter = @JniRuntime.base_adapter(
    fn() { 3 },
    fn(_i) { None },
    fn(i) { i.to_int64() },
    fn(_i, _c, _p) { None },
  ).unwrap()
  r.ns(
    "upcall.adapter BaseAdapter.getCount",
    java_loop(
      b"loopAdapter",
      b"(Landroid/widget/Adapter;I)J",
      adapter,
      iters / 10,
    ),
  )
  downcalls(r, iters, " gil-on")
  r.raw("upcall.counts", count.val.to_string() + " " + clicks.n.to_string())
  r.out.to_string()
}
