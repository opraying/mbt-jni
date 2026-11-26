///|
/// - **Overlay**: stdlib-traits

///|
/// Return the element at `index` in this `List`, checking pending JNI exceptions.
#alias("_[_]")
pub fn[E : @JniRuntime.JavaObject] List::get_at(
  self : List[E],
  index : Int32,
) -> E? raise @JniRuntime.JniError {
  let out = self.get(index)
  @JniRuntime.check_jni()
  out
}

///|
/// Replace the element at `index` in this `List`, checking pending JNI exceptions.
#alias("_[_]=_")
pub fn[E : @JniRuntime.JavaObject] List::put_at(
  self : List[E],
  index : Int32,
  value : E,
) -> Unit raise @JniRuntime.JniError {
  ignore(self.set(index, value))
  @JniRuntime.check_jni()
}

///|
/// Collect all elements of this `List` into a MoonBit `Array[E?]`.
pub fn[E : @JniRuntime.JavaObject] List::to_mbt_array(
  self : List[E],
) -> Array[E?] raise @JniRuntime.JniError {
  let out = self.iter().collect()
  @JniRuntime.check_jni()
  out
}

///|
/// Construct an `ArrayList[E]` populated with `values`.
pub fn[E : @JniRuntime.JavaObject] ArrayList::of(
  values : ArrayView[E],
) -> ArrayList[E] raise @JniRuntime.JniError {
  let list : ArrayList[E] = ArrayList::new()
  for value in values {
    ignore(list.add(value))
  }
  @JniRuntime.check_jni()
  list
}

///|
/// Look up `key` in this `Map`, checking pending JNI exceptions.
#alias("_[_]")
pub fn[K : @JavaLang.IsObject, V : @JniRuntime.JavaObject] Map::get_opt(
  self : Map[K, V],
  key : K,
) -> V? raise @JniRuntime.JniError {
  let out = self.get(Some(key))
  @JniRuntime.check_jni()
  out
}

///|
/// Associate `key` with `value` in this `Map`, checking pending JNI exceptions.
#alias("_[_]=_")
pub fn[K : @JniRuntime.JavaObject, V : @JniRuntime.JavaObject] Map::put_at(
  self : Map[K, V],
  key : K,
  value : V,
) -> Unit raise @JniRuntime.JniError {
  ignore(self.put(key, value))
  @JniRuntime.check_jni()
}

///|
/// Construct a `HashMap[K, V]` populated with `(key, value)` pairs.
pub fn[K : @JniRuntime.JavaObject, V : @JniRuntime.JavaObject] HashMap::of(
  entries : ArrayView[(K, V)],
) -> HashMap[K, V] raise @JniRuntime.JniError {
  let map : HashMap[K, V] = HashMap::new()
  for pair in entries {
    ignore(map.put(pair.0, pair.1))
  }
  @JniRuntime.check_jni()
  map
}
