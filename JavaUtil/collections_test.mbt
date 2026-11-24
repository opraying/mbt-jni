///|
test "JavaUtil collections extension symbols typecheck cleanly" {
  // Exercise polymorphic signatures on host without touching a null JVM handle.
  let use_list = fn(
    list : @JavaUtil.List[@JavaLang.JString],
    item : @JavaLang.JString,
  ) raise {
    ignore(list[0])
    list[0] = item
    let items : Array[@JavaLang.JString?] = list.to_mbt_array()
    ignore(items)
  }
  let use_map = fn(
    map : @JavaUtil.Map[@JavaLang.JString, @JavaLang.JString],
    k : @JavaLang.JString,
    v : @JavaLang.JString,
  ) raise {
    ignore(map[k])
    map[k] = v
  }
  ignore(use_list)
  ignore(use_map)
  let empty_al : Array[@JavaLang.JString] = []
  let empty_hm : Array[(@JavaLang.JString, @JavaLang.JString)] = []
  ignore(fn() raise { ignore(@JavaUtil.ArrayList::of(empty_al[:])) })
  ignore(fn() raise { ignore(@JavaUtil.HashMap::of(empty_hm[:])) })
}
