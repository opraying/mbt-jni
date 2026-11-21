///|
/// Java collection iteration shared by generated `iter()` / `iter2()`
/// methods. Each step is one JNI call through a lazily resolved interface
/// `MemberCell`, so any implementor (`ArrayList`, `HashSet`, a Kotlin list, …)
/// works. Elements come back as `JObject?` (`None` for a Java `null`); wrap
/// them with `T::from_jobject` or `@JniRuntime.cast`.
///
/// A Java exception thrown by `hasNext` / `next` (for example
/// `ConcurrentModificationException`) ends the iteration and stays pending
/// for the next `check_jni()`.

///|
let m_iterable_iterator : MemberCell = MemberCell::make(
  b"java/lang/Iterable",
  b"iterator",
  b"()Ljava/util/Iterator;",
  false,
)

///|
let m_iterator_has_next : MemberCell = MemberCell::make(
  b"java/util/Iterator",
  b"hasNext",
  b"()Z",
  false,
)

///|
let m_iterator_next : MemberCell = MemberCell::make(
  b"java/util/Iterator",
  b"next",
  b"()Ljava/lang/Object;",
  false,
)

///|
let m_enumeration_has_more : MemberCell = MemberCell::make(
  b"java/util/Enumeration",
  b"hasMoreElements",
  b"()Z",
  false,
)

///|
let m_enumeration_next : MemberCell = MemberCell::make(
  b"java/util/Enumeration",
  b"nextElement",
  b"()Ljava/lang/Object;",
  false,
)

///|
let m_map_entry_set : MemberCell = MemberCell::make(
  b"java/util/Map",
  b"entrySet",
  b"()Ljava/util/Set;",
  false,
)

///|
let m_entry_key : MemberCell = MemberCell::make(
  b"java/util/Map$Entry",
  b"getKey",
  b"()Ljava/lang/Object;",
  false,
)

///|
let m_entry_value : MemberCell = MemberCell::make(
  b"java/util/Map$Entry",
  b"getValue",
  b"()Ljava/lang/Object;",
  false,
)

///|
/// Drain a `java.util.Iterator`. The iterator is consumed as the `Iter` is.
pub fn java_iterator_iter(iterator : JObject) -> Iter[JObject?] {
  let args = Args::make(0)
  let mut done = false
  Iter::new(fn() {
    if done {
      return None
    }
    let more = m_iterator_has_next.invoke_bool(iterator, args)
    if !more || jni_failed() != 0 {
      done = true
      return None
    }
    let item = m_iterator_next.invoke_obj(iterator, args)
    if jni_failed() != 0 {
      done = true
      return None
    }
    Some(item)
  })
}

///|
/// Iterate any `java.lang.Iterable` (`List`, `Set`, `Queue`, …) in its own
/// iteration order. Calls `iterator()` once, when the `Iter` is created.
pub fn java_iterable_iter(iterable : JObject) -> Iter[JObject?] {
  match m_iterable_iterator.invoke_obj(iterable, Args::make(0)) {
    None => Iter::empty()
    Some(iterator) => java_iterator_iter(iterator)
  }
}

///|
/// Drain a legacy `java.util.Enumeration` (`Vector.elements()`, …).
pub fn java_enumeration_iter(enumeration : JObject) -> Iter[JObject?] {
  let args = Args::make(0)
  let mut done = false
  Iter::new(fn() {
    if done {
      return None
    }
    let more = m_enumeration_has_more.invoke_bool(enumeration, args)
    if !more || jni_failed() != 0 {
      done = true
      return None
    }
    let item = m_enumeration_next.invoke_obj(enumeration, args)
    if jni_failed() != 0 {
      done = true
      return None
    }
    Some(item)
  })
}

///|
/// Iterate the key/value pairs of a `java.util.Map` through `entrySet()`.
pub fn java_map_iter2(map : JObject) -> Iter2[JObject?, JObject?] {
  match m_map_entry_set.invoke_obj(map, Args::make(0)) {
    None => Iter2(Iter::empty())
    Some(entries) => {
      let it = java_iterable_iter(entries)
      let args = Args::make(0)
      Iter2::new(fn() {
        match it.next() {
          None => None
          Some(None) => Some((None, None))
          Some(Some(entry)) =>
            Some(
              (
                m_entry_key.invoke_obj(entry, args),
                m_entry_value.invoke_obj(entry, args),
              ),
            )
        }
      })
    }
  }
}
