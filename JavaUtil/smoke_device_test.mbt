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
      list.add_last(item)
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
  let list = @JavaUtil.ArrayList::new()
  assert_true(list.is_empty())
  for word in ["a", "b", "c"] {
    match @JavaLang.Object::from_string(word) {
      None => assert_true(false)
      Some(item) => assert_true(list.add(item))
    }
  }
  assert_true(!list.is_empty())
  let words = list.iter().map(o => o.unwrap().as_string()).collect()
  assert_eq(words, ["a", "b", "c"])
  let it = list.iterator()
  assert_true(it.has_next())
  assert_eq(it.iter().count(), 3)
  assert_true(!it.has_next())
  let map = @JavaUtil.TreeMap::new()
  for kv in [("k2", "v2"), ("k1", "v1")] {
    match (@JavaLang.Object::from_string(kv.0), @JavaLang.Object::from_string(kv.1)) {
      (Some(k), Some(v)) => ignore(map.put(k, v))
      _ => assert_true(false)
    }
  }
  let pairs : Array[String] = []
  for k, v in map {
    pairs.push(k.unwrap().as_string() + "=" + v.unwrap().as_string())
  }
  assert_eq(pairs, ["k1=v1", "k2=v2"])
  match @JavaLang.Object::from_string("k1") {
    None => assert_true(false)
    Some(k) => assert_true(map.contains_key(Some(k)))
  }
}
