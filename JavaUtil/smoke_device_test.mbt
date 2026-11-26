///|
/// port-status: smoke
test "array list stores an object" {
  if !@JniHarness.on_device() {
    return
  }
  let list = @JavaUtil.ArrayList::new()
  match @JavaLang.Object::from_string("m") {
    None => assert_true(false)
    Some(item) => {
      // `ArrayList.addLast` is API 35 (SequencedCollection); minSdk is 33.
      if @JniRuntime.device_api() >= 35 {
        list.add_last(item)
      } else {
        assert_true(list.add(item))
      }
      assert_eq(list.size(), 1)
    }
  }
}

///|
/// port-status: smoke
test "java collections: boolean returns and MoonBit iteration" {
  if !@JniHarness.on_device() {
    return
  }
  // Element types come from the Java `Signature` attribute: `ArrayList<E>`
  // becomes `ArrayList[E]`, so `iter()` yields typed `JString`s.
  let list : @JavaUtil.ArrayList[@JavaLang.JString] = @JavaUtil.ArrayList::new()
  assert_true(list.is_empty())
  for word in ["a", "b", "c"] {
    assert_true(list.add(@JavaLang.JString::new_string(word)))
  }
  assert_true(!list.is_empty())
  let words = list.iter().map(o => o.unwrap().to_string_()).collect()
  assert_eq(words, ["a", "b", "c"])
  assert_eq(list.get(1).map(s => s.to_string_()), Some("b"))
  let it = list.iterator()
  assert_true(it.has_next())
  assert_eq(it.iter().count(), 3)
  assert_true(!it.has_next())
  let map : @JavaUtil.TreeMap[@JavaLang.JString, @JavaLang.JString] = @JavaUtil.TreeMap::new()
  for kv in [("k2", "v2"), ("k1", "v1")] {
    ignore(
      map.put(
        @JavaLang.JString::new_string(kv.0),
        @JavaLang.JString::new_string(kv.1),
      ),
    )
  }
  let pairs : Array[String] = []
  for k, v in map {
    pairs.push(k.unwrap().to_string_() + "=" + v.unwrap().to_string_())
  }
  assert_eq(pairs, ["k1=v1", "k2=v2"])
  let k1 = @JavaLang.JString::new_string("k1")
  assert_true(map.contains_key(Some(k1)))
  assert_eq(map.get(Some(k1)).map(s => s.to_string_()), Some("v1"))
  // Erased escape hatch: every generic wrapper converts to its
  // `[@JniRuntime.JObject]` form.
  let erased : @JavaUtil.List[@JniRuntime.JObject] = list.as_list()
  assert_eq(erased.size(), 3)
}

///|
/// port-status: smoke
test "typed Optional, Class and inherited generic members" {
  if !@JniHarness.on_device() {
    return
  }
  let x = @JavaLang.JString::new_string("x")
  match @JavaUtil.Optional::of(x) {
    None => assert_true(false)
    Some(opt) => {
      assert_true(opt.is_present())
      assert_eq(opt.get().map(v => v.to_string_()), Some("x"))
      assert_eq(
        opt.or_else(@JavaLang.JString::new_string("y")).map(v => v.length()),
        Some(1),
      )
    }
  }
  let empty : @JavaUtil.Optional[@JavaLang.JString]? = @JavaUtil.Optional::empty()
  assert_true(empty.unwrap().is_empty())
  // `Class<T>.cast` returns `T`.
  let cls : @JavaLang.Class[@JavaLang.JString] = @JavaLang.Class::from_jobject(
    x.as_object().class().as_jobject(),
  )
  assert_eq(cls.name(), "java.lang.String")
  assert_eq(cls.cast(Some(x)).map(v => v.to_string_()), Some("x"))
  // `LinkedList<E>` inherits `getFirst`/`peek` typed through its supertypes.
  let deque : @JavaUtil.LinkedList[@JavaLang.JString] = @JavaUtil.LinkedList::new()
  deque.add_last(@JavaLang.JString::new_string("a"))
  deque.add_last(@JavaLang.JString::new_string("b"))
  assert_eq(deque.peek().map(v => v.to_string_()), Some("a"))
  assert_eq(deque.last().map(v => v.to_string_()), Some("b"))
  let hm : @JavaUtil.HashMap[@JavaLang.JString, @JavaLang.Integer] = @JavaUtil.HashMap::new()
  ignore(hm.put(x, @JavaLang.Integer::value_of_int(7)))
  let mut total = 0
  for _, v in hm {
    total = total + v.unwrap().int_value()
  }
  assert_eq(total, 7)
}
