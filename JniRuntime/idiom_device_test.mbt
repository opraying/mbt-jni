///|
/// Wave 5 Phase B: narrow primitive returns, typed array idioms, Java
/// collection iteration, and `JniError` diagnostics.

///|
fn js(text : String) -> @JniRuntime.JObject {
  match @JniRuntime.jstring(text) {
    Some(obj) => obj
    None => {
      assert_true(false) catch {
        _ => ()
      }
      @JniRuntime.null_object()
    }
  }
}

///|
test "boolean/byte/char/short returns cross JNI" {
  if !@JniHarness.on_device() {
    return
  }
  let is_empty = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"isEmpty",
    b"()Z",
    false,
  )
  assert_true(is_empty.invoke_bool(js(""), @JniRuntime.Args::make(0)))
  assert_true(!is_empty.invoke_bool(js("x"), @JniRuntime.Args::make(0)))
  let char_at = @JniRuntime.MemberCell::make(
    b"java/lang/String",
    b"charAt",
    b"(I)C",
    false,
  )
  let a1 = @JniRuntime.Args::make(1)
  a1.set_i32(0, 1)
  assert_eq(char_at.invoke_char(js("A\u{4E16}"), a1), (0x4E16 : UInt16))
  let is_digit = @JniRuntime.MemberCell::make(
    b"java/lang/Character",
    b"isDigit",
    b"(C)Z",
    true,
  )
  let d = @JniRuntime.Args::make(1)
  d.set_u16(0, 0x37)
  assert_true(is_digit.invoke_static_bool(d))
  d.set_u16(0, 0x41)
  assert_true(!is_digit.invoke_static_bool(d))
  let upper = @JniRuntime.MemberCell::make(
    b"java/lang/Character",
    b"toUpperCase",
    b"(C)C",
    true,
  )
  let u = @JniRuntime.Args::make(1)
  u.set_u16(0, 0x71)
  assert_eq(upper.invoke_static_char(u), (0x51 : UInt16))
  let parse_byte = @JniRuntime.MemberCell::make(
    b"java/lang/Byte",
    b"parseByte",
    b"(Ljava/lang/String;)B",
    true,
  )
  let pb = @JniRuntime.Args::make(1)
  let neg = js("-5")
  pb.set_obj(0, neg)
  assert_eq(parse_byte.invoke_static_byte(pb), (0xFB : Byte))
  @JniRuntime.keepalive(neg)
  let parse_short = @JniRuntime.MemberCell::make(
    b"java/lang/Short",
    b"parseShort",
    b"(Ljava/lang/String;)S",
    true,
  )
  let ps = @JniRuntime.Args::make(1)
  let text = js("-300")
  ps.set_obj(0, text)
  assert_eq(parse_short.invoke_static_i16(ps), (-300 : Int16))
  @JniRuntime.keepalive(text)
  let short_value = @JniRuntime.MemberCell::make(
    b"java/lang/Short",
    b"shortValue",
    b"()S",
    false,
  )
  let value_of = @JniRuntime.MemberCell::make(
    b"java/lang/Short",
    b"valueOf",
    b"(S)Ljava/lang/Short;",
    true,
  )
  let vs = @JniRuntime.Args::make(1)
  vs.set_i16(0, -7)
  match value_of.invoke_static_obj(vs) {
    None => assert_true(false)
    Some(boxed) =>
      assert_eq(
        short_value.invoke_i16(boxed, @JniRuntime.Args::make(0)),
        (-7 : Int16),
      )
  }
}

///|
test "a throwing narrow call raises JniError with Throwable.toString()" {
  if !@JniHarness.on_device() {
    return
  }
  let parse_byte = @JniRuntime.MemberCell::make(
    b"java/lang/Byte",
    b"parseByte",
    b"(Ljava/lang/String;)B",
    true,
  )
  let args = @JniRuntime.Args::make(1)
  let bad = js("zz")
  args.set_obj(0, bad)
  assert_eq(parse_byte.invoke_static_byte(args), (0 : Byte))
  @JniRuntime.keepalive(bad)
  let msg = try {
    @JniRuntime.check_jni()
    ""
  } catch {
    err => err.to_string()
  }
  assert_true(msg.has_prefix("java.lang.NumberFormatException"))
  assert_true(msg.contains("zz"))
}

///|
test "checked exception prints its Throwable.toString()" {
  if !@JniHarness.on_device() {
    return
  }
  let fail = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"checkedFail",
    b"()V",
    true,
  )
  fail.invoke_static_void(@JniRuntime.Args::make(0))
  let msg = try {
    @JniRuntime.check_jni()
    ""
  } catch {
    err => err.to_string()
  }
  assert_eq(msg, "java.io.IOException: checked-boom")
  let missing : @JniRuntime.JniError = @JniRuntime.Missing
  assert_eq(missing.to_string(), "JniError.Missing")
  fail.invoke_static_void(@JniRuntime.Args::make(0))
  let err = try {
    @JniRuntime.check_jni()
    missing
  } catch {
    e => e
  }
  assert_eq(err, err)
  assert_true(err != missing)
}

///|
test "typed primitive arrays: length, index, bulk copy, iter, Show, Eq" {
  if !@JniHarness.on_device() {
    return
  }
  let ints = @JniRuntime.JIntArray::from_array([1, 2, 3]).unwrap()
  assert_eq(ints.length(), 3)
  assert_true(!ints.is_empty())
  assert_eq(ints[1], 2)
  ints[1] = 5
  assert_eq(ints.get(1), 5)
  assert_eq(ints.to_array(), [1, 5, 3])
  let mut sum = 0
  for x in ints.iter() {
    sum = sum + x
  }
  assert_eq(sum, 9)
  assert_eq(ints.to_string(), "[1, 5, 3]")
  let same = @JniRuntime.JIntArray::from_jobject(ints.as_jobject())
  assert_eq(ints, same)
  assert_eq(ints.hash(), same.hash())
  let other = @JniRuntime.JIntArray::from_array([1, 5, 3]).unwrap()
  assert_true(ints != other)
  let bytes = @JniRuntime.JByteArray::from_bytes(b"\x01\x02\xff").unwrap()
  assert_eq(bytes.length(), 3)
  assert_eq(bytes.to_bytes(), b"\x01\x02\xff")
  assert_eq(bytes[2], b'\xff')
  assert_eq(bytes.to_string(), "[1, 2, 255]")
  let flags = @JniRuntime.JBooleanArray::from_array([true, false]).unwrap()
  assert_eq(flags.to_array(), [true, false])
  flags[1] = true
  assert_eq(flags.to_string(), "[true, true]")
  let chars = @JniRuntime.JCharArray::make(2).unwrap()
  chars[0] = 0x4E16
  assert_eq(chars.to_array(), [0x4E16, 0])
  let shorts = @JniRuntime.JShortArray::from_array([-1, 2]).unwrap()
  assert_eq(shorts.iter().collect(), [-1, 2])
  let longs = @JniRuntime.JLongArray::from_array([1L << 40]).unwrap()
  assert_eq(longs[0], 1L << 40)
  let floats = @JniRuntime.JFloatArray::from_array([1.5]).unwrap()
  assert_eq(floats[0], 1.5)
  let doubles = @JniRuntime.JDoubleArray::from_array([2.25, 4.5]).unwrap()
  assert_eq(doubles.to_string(), "[2.25, 4.5]")
  let empty = @JniRuntime.JIntArray::make(0).unwrap()
  assert_true(empty.is_empty())
  assert_eq(empty.iter().count(), 0)
}

///|
priv struct Str {
  obj : @JniRuntime.JObject
}

///|
impl @JniRuntime.JavaObject for Str with as_jobject(self) {
  self.obj
}

///|
impl @JniRuntime.JavaObject for Str with from_jobject(obj) {
  { obj, }
}

///|
impl @JniRuntime.JavaObject for Str with static_class_name() {
  Some(b"java/lang/String")
}

///|
test "typed object arrays: make, index, iter, Show" {
  if !@JniHarness.on_device() {
    return
  }
  let arr : @JniRuntime.JObjectArray[Str] = @JniRuntime.JObjectArray::from_array([
    Some(Str::{ obj: js("a") }),
    None,
    Some(Str::{ obj: js("b") }),
  ]).unwrap()
  assert_eq(arr.length(), 3)
  assert_true(arr[1] is None)
  match arr[2] {
    Some(s) => assert_eq(s.obj.as_string(), "b")
    None => assert_true(false)
  }
  assert_eq(arr.to_string(), "[a, null, b]")
  arr[1] = Some(Str::{ obj: js("z") })
  let texts = arr
    .iter()
    .map(fn(s) {
      match s {
        Some(s) => s.obj.as_string()
        None => "-"
      }
    })
    .collect()
  assert_eq(texts, ["a", "z", "b"])
}

///|
test "Java collections iterate as MoonBit Iter / Iter2" {
  if !@JniHarness.on_device() {
    return
  }
  let list_new = @JniRuntime.MemberCell::make(
    b"java/util/ArrayList",
    b"<init>",
    b"()V",
    false,
  )
  let list_add = @JniRuntime.MemberCell::make(
    b"java/util/ArrayList",
    b"add",
    b"(Ljava/lang/Object;)Z",
    false,
  )
  let list = list_new.invoke_new(@JniRuntime.Args::make(0)).unwrap()
  for word in ["x", "y", "z"] {
    let args = @JniRuntime.Args::make(1)
    let item = js(word)
    args.set_obj(0, item)
    assert_true(list_add.invoke_bool(list, args))
    @JniRuntime.keepalive(item)
  }
  let words = @JniRuntime.java_iterable_iter(list)
    .map(fn(o) {
      match o {
        Some(o) => o.as_string()
        None => "-"
      }
    })
    .collect()
  assert_eq(words, ["x", "y", "z"])
  let map_new = @JniRuntime.MemberCell::make(
    b"java/util/TreeMap",
    b"<init>",
    b"()V",
    false,
  )
  let map_put = @JniRuntime.MemberCell::make(
    b"java/util/TreeMap",
    b"put",
    b"(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
    false,
  )
  let map = map_new.invoke_new(@JniRuntime.Args::make(0)).unwrap()
  for kv in [("b", "2"), ("a", "1")] {
    let args = @JniRuntime.Args::make(2)
    let k = js(kv.0)
    let v = js(kv.1)
    args.set_obj(0, k)
    args.set_obj(1, v)
    ignore(map_put.invoke_obj(map, args))
    @JniRuntime.keepalive(k)
    @JniRuntime.keepalive(v)
  }
  let pairs : Array[String] = []
  for k, v in @JniRuntime.java_map_iter2(map) {
    pairs.push(k.unwrap().as_string() + "=" + v.unwrap().as_string())
  }
  assert_eq(pairs, ["a=1", "b=2"])
}