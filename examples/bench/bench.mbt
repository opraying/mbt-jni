///|
extern "C" fn jni_bench_now() -> Int64 = "jni_bench_now"

///|
extern "C" fn jni_bench_nop() -> Unit = "jni_bench_nop"

///|
extern "C" fn jni_bench_mark() -> Unit = "jni_bench_mark"

///|
fn line(label : String, total : Int64) -> String {
  label + " " + (total / 1000000L).to_string() + "\n"
}

///|
fn best5(measure : () -> Int64) -> Int64 {
  let mut n = 0
  let mut best = 9223372036854775807L
  while n < 5 {
    let total = measure()
    if total < best {
      best = total
    }
    n = n + 1
  }
  best
}

///|
fn loop_i32(cell : @JniRuntime.MemberCell, args : @JniRuntime.Args) -> Int64 {
  let start = jni_bench_now()
  let mut i = 0
  while i < 1000000 {
    let _ = cell.invoke_static_i32(args)
    i = i + 1
  }
  jni_bench_now() - start
}

///|
#export_name("jni_mbt_bench")
pub fn run() -> String {
  let value = @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe",
    b"value",
    b"()I",
    true,
  )
  let set_i = @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe",
    b"set",
    b"(I)V",
    false,
  )
  let set_s = @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe",
    b"setText",
    b"(Ljava/lang/String;)V",
    false,
  )
  let set_o = @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe",
    b"setObj",
    b"(Ljava/lang/Object;)V",
    false,
  )
  let box = @JniRuntime.MemberCell::make(
    b"research/mbt/bench/Probe",
    b"box",
    b"()Lresearch/mbt/bench/Probe;",
    true,
  )
  let empty = @JniRuntime.Args::make(0)
  let warm = value.invoke_static_i32(empty)
  let full = best5(() => loop_i32(value, empty))
  let ffi = best5(() => {
    let start = jni_bench_now()
    let mut i = 0
    while i < 1000000 {
      jni_bench_nop()
      i = i + 1
    }
    jni_bench_now() - start
  })
  let text = match @JniRuntime.jstring("m") {
    Some(text) => text
    None => return "string missing\n"
  }
  let (iv_alloc, iv_reuse, str_alloc, str_reuse, obj_alloc, obj_reuse) = match box.invoke_static_obj(empty) {
    None => (0L, 0L, 0L, 0L, 0L, 0L)
    Some(recv) => {
      let iv_alloc = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = @JniRuntime.Args::make(1)
          args.set_i32(0, 1)
          set_i.invoke_void(recv, args)
          i = i + 1
        }
        jni_bench_now() - start
      })
      let iv_reuse = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = set_i.borrow_args(1)
          args.set_i32(0, 1)
          set_i.invoke_void(recv, args)
          set_i.release_args()
          i = i + 1
        }
        jni_bench_now() - start
      })
      let str_alloc = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = @JniRuntime.Args::make(1)
          args.set_obj(0, text)
          set_s.invoke_void(recv, args)
          @JniRuntime.keepalive(text)
          i = i + 1
        }
        jni_bench_now() - start
      })
      let str_reuse = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = set_s.borrow_args(1)
          args.set_obj(0, text)
          set_s.invoke_void(recv, args)
          set_s.release_args()
          @JniRuntime.keepalive(text)
          i = i + 1
        }
        jni_bench_now() - start
      })
      let obj_alloc = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = @JniRuntime.Args::make(1)
          args.set_obj(0, recv)
          set_o.invoke_void(recv, args)
          @JniRuntime.keepalive(recv)
          i = i + 1
        }
        jni_bench_now() - start
      })
      let obj_reuse = best5(() => {
        let start = jni_bench_now()
        let mut i = 0
        while i < 1000000 {
          let args = set_o.borrow_args(1)
          args.set_obj(0, recv)
          set_o.invoke_void(recv, args)
          set_o.release_args()
          @JniRuntime.keepalive(recv)
          i = i + 1
        }
        jni_bench_now() - start
      })
      (iv_alloc, iv_reuse, str_alloc, str_reuse, obj_alloc, obj_reuse)
    }
  }
  let value_of = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"valueOf",
    b"(I)Ljava/lang/String;",
    true,
  )
  let mut peak_global = @JniRuntime.live_globals()
  let global_start = jni_bench_now()
  let mut i = 0
  while i < 100000 {
    let args = value_of.borrow_args(1)
    args.set_i32(0, i)
    match value_of.invoke_static_obj(args) {
      Some(obj) => {
        let live = @JniRuntime.live_globals()
        if live > peak_global {
          peak_global = live
        }
        ignore(obj)
      }
      None => ()
    }
    value_of.release_args()
    i = i + 1
  }
  let global_ns = jni_bench_now() - global_start
  let mut peak_local = @JniRuntime.live_globals()
  let local_start = jni_bench_now()
  i = 0
  while i < 100000 {
    try {
      let n = i
      @JniRuntime.with_local_frame(4, fn() {
        let args = value_of.borrow_args(1)
        args.set_i32(0, n)
        ignore(value_of.invoke_static_local(args))
        value_of.release_args()
      })
    } catch {
      _ => ()
    }
    let live = @JniRuntime.live_globals()
    if live > peak_local {
      peak_local = live
    }
    i = i + 1
  }
  let local_ns = jni_bench_now() - local_start
  jni_bench_mark()
  let deadline = jni_bench_now() + 3000000000L
  while jni_bench_now() < deadline {
    let _ = value.invoke_static_i32(empty)
  }
  "probe " + warm.to_string() + "\n" +
  line("d ()I", full) +
  line("e empty extern", ffi) +
  line("d (I)V alloc", iv_alloc) +
  line("d (I)V reuse", iv_reuse) +
  line("d (String)V alloc", str_alloc) +
  line("d (String)V reuse", str_reuse) +
  line("d (Object)V alloc", obj_alloc) +
  line("d (Object)V reuse", obj_reuse) +
  "global String.valueOf " +
  (global_ns / 100000L).to_string() +
  "\n" +
  "local String.valueOf " +
  (local_ns / 100000L).to_string() +
  "\n" +
  "peak global " +
  peak_global.to_string() +
  "\n" +
  "peak local " +
  peak_local.to_string() +
  "\n"
}
