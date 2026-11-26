///|
/// Runtime side of the generated Java subclasses (`[subclass]` in
/// translation-config.toml, see JniTools/TRANSLATOR.md). A stub such as
/// `mbt.sub.androidx.work.Worker` keeps one handle from `pin_override`.
/// Each overridden method calls `MbtHandler.call(handle, key, [this, args...])`.
/// `MbtHandler.track` releases the handle (and the MoonBit value behind it)
/// after the Java object is collected: a `PhantomReference` drained by one
/// daemon thread (`mbt-release`).

///|
/// Pins `dispatch` for one subclass instance and returns the handle the Java
/// stub keeps. `dispatch` gets the stub (`host`), the method key, and the
/// arguments with the stub itself at index 0 (primitives arrive boxed).
/// A `raise` becomes a `RuntimeException` from the overridden method.
pub fn pin_override(
  dispatch : (JObject, String, Array[JObject?]) -> JObject? raise,
) -> Int64 {
  pin_named((key, args) => {
    match args.get(0) {
      Some(Some(host)) => dispatch(host, key, args)
      _ => raise Missing
    }
  })
}

///|
#borrow(closure, fast_closure)
extern "C" fn jni_pin_fast_handler(
  invoke : FuncRef[
    ((String, FixedArray[Int64]) -> NullableObject, String, FixedArray[Int64]) -> NullableObject,
  ],
  closure : (String, FixedArray[Int64]) -> NullableObject,
  fast : FuncRef[
    (
      (String, Int64, Int64, Int32, Int32, Int32, Int32, Int32) -> Int32,
      String,
      Int64,
      Int64,
      Int32,
      Int32,
      Int32,
      Int32,
      Int32,
    ) -> Int32,
  ],
  fast_closure : (String, Int64, Int64, Int32, Int32, Int32, Int32, Int32) -> Int32,
) -> Int64 = "jni_pin_fast_handler"

///|
/// Pins `dispatch_slow` together with a direct unboxed `dispatch_fast` handler
/// for hot `@jni_subclass` signatures (`()V`, `(I)V`, `(II)V`, `(IIII)V`,
/// `(ZIIII)V`, `(Object)V`, `(Object)Z`), avoiding Java boxing and `Object[]`.
pub fn pin_override_fast(
  dispatch_slow : (JObject, String, Array[JObject?]) -> JObject? raise,
  dispatch_fast : (JObject, String, JObject?, Int32, Int32, Int32, Int32, Int32) -> Int32 raise,
) -> Int64 {
  let adapted_slow = fn(
    name : String,
    packed : FixedArray[Int64],
  ) -> NullableObject {
    let args : Array[JObject?] = []
    let mut i = 0
    while i < packed.length() {
      let bits = packed[i]
      if bits == 0L {
        args.push(None)
      } else {
        args.push(Some(jni_bits_object(bits)))
      }
      i = i + 1
    }
    try {
      match args.get(0) {
        Some(Some(host)) =>
          match dispatch_slow(host, name, args) {
            Some(obj) => jni_as_nullable(obj)
            None => jni_nullable_null()
          }
        _ => raise Missing
      }
    } catch {
      caught => {
        jni_note_raise(caught.to_string())
        jni_nullable_null()
      }
    }
  }
  let adapted_fast = fn(
    name : String,
    self_bits : Int64,
    obj0_bits : Int64,
    a0 : Int32,
    a1 : Int32,
    a2 : Int32,
    a3 : Int32,
    a4 : Int32,
  ) -> Int32 {
    if self_bits == 0L {
      jni_note_raise("Missing")
      return 0
    }
    let host = jni_bits_object(self_bits)
    let obj0 = if obj0_bits == 0L {
      None
    } else {
      Some(jni_bits_object(obj0_bits))
    }
    dispatch_fast(host, name, obj0, a0, a1, a2, a3, a4) catch {
      caught => {
        jni_note_raise(caught.to_string())
        0
      }
    }
  }
  jni_pin_fast_handler(
    fn(call, name, packed) { call(name, packed) },
    adapted_slow,
    fn(call, name, self_bits, obj0_bits, a0, a1, a2, a3, a4) {
      call(name, self_bits, obj0_bits, a0, a1, a2, a3, a4)
    },
    adapted_fast,
  )
}

///|
/// Releases a handle from `pin_override` that no Java object took over
/// (the stub constructor failed). `MbtHandler.track` releases the others.
pub fn drop_override(handle : Int64) -> Unit {
  jni_release_handler(handle)
}

///|
let m_register_factory : MemberCell = MemberCell::make(
  b"mbt/runtime/MbtHandler", b"registerFactory", b"(Ljava/lang/String;J)V", true,
)

///|
let m_replace_factory : MemberCell = MemberCell::make(
  b"mbt/runtime/MbtHandler", b"replaceFactory", b"(Ljava/lang/String;J)V", true,
)

///|
/// Java code that creates `stub` itself (WorkManager, FragmentManager, the
/// manifest) uses the stub constructors without a handle; each such instance
/// calls `make` with the new object for its handle (`pin_override`).
/// `stub` is the JNI class name.
///
/// One factory per stub class: when `stub` already has one this raises
/// `JniError::Exception` (`IllegalStateException`) and keeps the old one.
/// Use `replace_override_factory` to swap it.
pub fn register_override_factory(
  stub : String,
  make : (JObject) -> Int64 raise,
) -> Unit raise JniError {
  install_factory(m_register_factory, stub, make)
}

///|
/// Installs `make` as the factory of `stub`, replacing an earlier one (or
/// registering the first). Thread-safe: a Java constructor already running
/// the old factory finishes with it, and the old factory is released after.
pub fn replace_override_factory(
  stub : String,
  make : (JObject) -> Int64 raise,
) -> Unit raise JniError {
  install_factory(m_replace_factory, stub, make)
}

///|
fn install_factory(
  cell : MemberCell,
  stub : String,
  make : (JObject) -> Int64 raise,
) -> Unit raise JniError {
  let handle = pin_named((_key, args) => {
    match args.get(0) {
      Some(Some(host)) => Some(box_long(make(host)))
      _ => raise Missing
    }
  })
  let name = match jstring(stub) {
    Some(obj) => obj
    None => {
      jni_release_handler(handle)
      check_jni()
      raise Missing
    }
  }
  let args = cell.borrow_args(2)
  args.set_obj(0, name)
  args.set_i64(1, handle)
  cell.invoke_static_void(args)
  cell.release_args()
  keepalive(name)
  // Java keeps `handle` only when the call returned normally.
  errdefer jni_release_handler(handle)
  check_jni()
}

///|
fn boxed(cell : MemberCell, args : Args) -> JObject {
  let value = cell.invoke_static_obj(args)
  cell.release_args()
  match value {
    Some(obj) => obj
    None => {
      abort_null()
      null_object()
    }
  }
}

///|
let m_box_bool : MemberCell = MemberCell::make(
  b"java/lang/Boolean", b"valueOf", b"(Z)Ljava/lang/Boolean;", true,
)

///|
let m_box_byte : MemberCell = MemberCell::make(
  b"java/lang/Byte", b"valueOf", b"(B)Ljava/lang/Byte;", true,
)

///|
let m_box_char : MemberCell = MemberCell::make(
  b"java/lang/Character", b"valueOf", b"(C)Ljava/lang/Character;", true,
)

///|
let m_box_short : MemberCell = MemberCell::make(
  b"java/lang/Short", b"valueOf", b"(S)Ljava/lang/Short;", true,
)

///|
let m_box_int : MemberCell = MemberCell::make(
  b"java/lang/Integer", b"valueOf", b"(I)Ljava/lang/Integer;", true,
)

///|
let m_box_long : MemberCell = MemberCell::make(
  b"java/lang/Long", b"valueOf", b"(J)Ljava/lang/Long;", true,
)

///|
let m_box_float : MemberCell = MemberCell::make(
  b"java/lang/Float", b"valueOf", b"(F)Ljava/lang/Float;", true,
)

///|
let m_box_double : MemberCell = MemberCell::make(
  b"java/lang/Double", b"valueOf", b"(D)Ljava/lang/Double;", true,
)

///|
/// `Boolean.valueOf`.
pub fn box_bool(value : Bool) -> JObject {
  let args = m_box_bool.borrow_args(1)
  args.set_bool(0, value)
  boxed(m_box_bool, args)
}

///|
/// `Byte.valueOf`.
pub fn box_byte(value : Byte) -> JObject {
  let args = m_box_byte.borrow_args(1)
  args.set_byte(0, value)
  boxed(m_box_byte, args)
}

///|
/// `Character.valueOf`.
pub fn box_char(value : UInt16) -> JObject {
  let args = m_box_char.borrow_args(1)
  args.set_u16(0, value)
  boxed(m_box_char, args)
}

///|
/// `Short.valueOf`.
pub fn box_short(value : Int16) -> JObject {
  let args = m_box_short.borrow_args(1)
  args.set_i16(0, value)
  boxed(m_box_short, args)
}

///|
/// `Integer.valueOf`.
pub fn box_int(value : Int32) -> JObject {
  let args = m_box_int.borrow_args(1)
  args.set_i32(0, value)
  boxed(m_box_int, args)
}

///|
/// `Long.valueOf`.
pub fn box_long(value : Int64) -> JObject {
  let args = m_box_long.borrow_args(1)
  args.set_i64(0, value)
  boxed(m_box_long, args)
}

///|
/// `Float.valueOf`.
pub fn box_float(value : Float) -> JObject {
  let args = m_box_float.borrow_args(1)
  args.set_f32(0, value)
  boxed(m_box_float, args)
}

///|
/// `Double.valueOf`.
pub fn box_double(value : Double) -> JObject {
  let args = m_box_double.borrow_args(1)
  args.set_f64(0, value)
  boxed(m_box_double, args)
}

///|
let m_unbox_bool : MemberCell = MemberCell::make(
  b"java/lang/Boolean", b"booleanValue", b"()Z", false,
)

///|
let m_unbox_char : MemberCell = MemberCell::make(
  b"java/lang/Character", b"charValue", b"()C", false,
)

///|
let m_unbox_byte : MemberCell = MemberCell::make(
  b"java/lang/Number", b"byteValue", b"()B", false,
)

///|
let m_unbox_short : MemberCell = MemberCell::make(
  b"java/lang/Number", b"shortValue", b"()S", false,
)

///|
let m_unbox_int : MemberCell = MemberCell::make(
  b"java/lang/Number", b"intValue", b"()I", false,
)

///|
let m_unbox_long : MemberCell = MemberCell::make(
  b"java/lang/Number", b"longValue", b"()J", false,
)

///|
let m_unbox_float : MemberCell = MemberCell::make(
  b"java/lang/Number", b"floatValue", b"()F", false,
)

///|
let m_unbox_double : MemberCell = MemberCell::make(
  b"java/lang/Number", b"doubleValue", b"()D", false,
)

///|
/// `Boolean.booleanValue`; `false` for `None`.
pub fn unbox_bool(value : JObject?) -> Bool {
  match value {
    None => false
    Some(obj) => m_unbox_bool.invoke_bool(obj, Args::make(0))
  }
}

///|
/// `Character.charValue`; `0` for `None`.
pub fn unbox_char(value : JObject?) -> UInt16 {
  match value {
    None => 0
    Some(obj) => m_unbox_char.invoke_char(obj, Args::make(0))
  }
}

///|
/// `Number.byteValue`; `0` for `None`.
pub fn unbox_byte(value : JObject?) -> Byte {
  match value {
    None => b'\x00'
    Some(obj) => m_unbox_byte.invoke_byte(obj, Args::make(0))
  }
}

///|
/// `Number.shortValue`; `0` for `None`.
pub fn unbox_short(value : JObject?) -> Int16 {
  match value {
    None => 0
    Some(obj) => m_unbox_short.invoke_i16(obj, Args::make(0))
  }
}

///|
/// `Number.intValue`; `0` for `None`.
pub fn unbox_int(value : JObject?) -> Int32 {
  match value {
    None => 0
    Some(obj) => m_unbox_int.invoke_i32(obj, Args::make(0))
  }
}

///|
/// `Number.longValue`; `0` for `None`.
pub fn unbox_long(value : JObject?) -> Int64 {
  match value {
    None => 0
    Some(obj) => m_unbox_long.invoke_i64(obj, Args::make(0))
  }
}

///|
/// `Number.floatValue`; `0` for `None`.
pub fn unbox_float(value : JObject?) -> Float {
  match value {
    None => 0
    Some(obj) => m_unbox_float.invoke_f32(obj, Args::make(0))
  }
}

///|
/// `Number.doubleValue`; `0` for `None`.
pub fn unbox_double(value : JObject?) -> Double {
  match value {
    None => 0
    Some(obj) => m_unbox_double.invoke_f64(obj, Args::make(0))
  }
}
