///|
/// §3.6. `since` first, so a meth added in a later API cannot take the bare name.
pub fn name_overloads(
  methods : Array[RichMethod],
  config : TransConfig,
) -> Array[RichMethod] {
  let groups = @hashmap.HashMap::HashMap([])
  let mut i = 0
  while i < methods.length() {
    let key = methods[i].name
    match groups.get(key) {
      None => groups.set(key, [i])
      Some(bucket) => bucket.push(i)
    }
    i = i + 1
  }
  let named = methods
  i = 0
  while i < named.length() {
    let meth = named[i]
    // Pins are keyed by the declaring class, so a subclass that inherits the
    // method (Button from TextView) binds the same name as the declarer.
    let pin = match
      config.overload_name(meth.owner, meth.name, meth.descriptor) {
      Some(moon) => Some(moon)
      None =>
        if meth.declared != meth.owner {
          config.overload_name(meth.declared, meth.name, meth.descriptor)
        } else {
          None
        }
    }
    match pin {
      Some(moon) => {
        named[i].moon_name = sanitize_moon(moon)
        named[i].pinned = true
      }
      None => ()
    }
    i = i + 1
  }
  let buckets = groups.to_array()
  let mut g = 0
  while g < buckets.length() {
    assign_group(named, buckets[g].1)
    g = g + 1
  }
  drop_get_prefixes(named, buckets)
  disambiguate(named)
  named
}

///|
fn can_strip_getter(meth : RichMethod) -> String? {
  if meth.is_ctor || meth.pinned || arg_count(meth.descriptor) != 0 {
    return None
  }
  let bare = snake(meth.name)
  if !starts_with(bare, "get_") || bare.length() <= 4 {
    return None
  }
  let stripped = slice_between(bare, 4, bare.length())
  if is_moon_keyword(stripped) ||
    stripped == "cast" ||
    stripped == "new" ||
    stripped == "from_jobject" ||
    stripped == "static_class_name" ||
    stripped == "to_repr" ||
    starts_with(stripped, "as_") ||
    starts_with(stripped, "set_") ||
    starts_with(stripped, "is_") ||
    starts_with(stripped, "has_") ||
    starts_with(stripped, "can_") {
    return None
  }
  let chars = stripped.to_array()
  if chars.length() == 0 || (chars[0] >= '0' && chars[0] <= '9') {
    return None
  }
  Some(stripped)
}

///|
fn drop_get_prefixes(
  methods : Array[RichMethod],
  buckets : Array[(String, Array[Int32])],
) -> Unit {
  let cands : Array[String?] = Array::make(methods.length(), None)
  let cand_counts = @hashmap.HashMap::HashMap([])
  let taken = @hashmap.HashMap::HashMap([])
  let mut i = 0
  while i < methods.length() {
    match can_strip_getter(methods[i]) {
      Some(stripped) => {
        cands[i] = Some(stripped)
        cand_counts.set(stripped, cand_counts.get(stripped).unwrap_or(0) + 1)
      }
      None => taken.set(methods[i].moon_name, 1)
    }
    i = i + 1
  }
  let mut g = 0
  while g < buckets.length() {
    let idxs = buckets[g].1
    let mut stripped_any = false
    let mut j = 0
    while j < idxs.length() {
      let at = idxs[j]
      match cands[at] {
        Some(stripped) =>
          if taken.get(stripped) is None &&
            cand_counts.get(stripped).unwrap_or(0) == 1 {
            methods[at].moon_name = sanitize_moon(stripped)
            methods[at].pinned = true
            taken.set(stripped, 1)
            stripped_any = true
          }
        None => ()
      }
      j = j + 1
    }
    if stripped_any && idxs.length() > 1 {
      assign_group(methods, idxs)
    }
    g = g + 1
  }
}

///|
fn sanitize_moon(name : String) -> String {
  if is_moon_keyword(name) {
    name + "_"
  } else {
    name
  }
}

///|
fn assign_group(methods : Array[RichMethod], idxs : Array[Int32]) -> Unit {
  let mut best = -1
  let mut i = 0
  while i < idxs.length() {
    let at = idxs[i]
    if !methods[at].pinned {
      if best < 0 || rank_better(methods[at], methods[best]) {
        best = at
      }
    }
    i = i + 1
  }
  let bare = if idxs.length() == 0 {
    ""
  } else if methods[idxs[0]].is_ctor {
    "new"
  } else {
    snake(methods[idxs[0]].name)
  }
  let mut bare_taken = false
  i = 0
  while i < idxs.length() {
    if methods[idxs[i]].pinned && methods[idxs[i]].moon_name == bare {
      bare_taken = true
    }
    i = i + 1
  }
  let mut bare_desc = ""
  if bare_taken {
    i = 0
    while i < idxs.length() {
      if methods[idxs[i]].pinned && methods[idxs[i]].moon_name == bare {
        bare_desc = methods[idxs[i]].descriptor
      }
      i = i + 1
    }
  } else if best >= 0 {
    bare_desc = methods[best].descriptor
  }
  i = 0
  while i < idxs.length() {
    let at = idxs[i]
    if !methods[at].pinned {
      if at == best && !bare_taken {
        methods[at].moon_name = sanitize_moon(bare)
      } else {
        methods[at].moon_name = sanitize_moon(
          bare + "_" + arg_suffix(methods[at].descriptor, bare_desc),
        )
      }
    }
    i = i + 1
  }
}

///|
fn rank_better(a : RichMethod, b : RichMethod) -> Bool {
  let asince = if a.since <= 0 { 1000000000 } else { a.since }
  let bsince = if b.since <= 0 { 1000000000 } else { b.since }
  if asince != bsince {
    return asince < bsince
  }
  let ap = arg_count(a.descriptor)
  let bp = arg_count(b.descriptor)
  if ap != bp {
    return ap < bp
  }
  let ar = ref_count(a.descriptor)
  let br = ref_count(b.descriptor)
  if ar != br {
    return ar > br
  }
  str_cmp(a.descriptor, b.descriptor) < 0
}

///|
fn disambiguate(methods : Array[RichMethod]) -> Unit {
  let mut round = 0
  while round < 6 && disambiguate_once(methods) {
    round = round + 1
  }
}

///|
fn disambiguate_once(methods : Array[RichMethod]) -> Bool {
  let mut changed = false
  let groups = @hashmap.HashMap::HashMap([])
  let mut i = 0
  while i < methods.length() {
    let key = methods[i].moon_name
    match groups.get(key) {
      None => groups.set(key, [i])
      Some(bucket) => bucket.push(i)
    }
    i = i + 1
  }
  let buckets = groups.to_array()
  let mut g = 0
  while g < buckets.length() {
    let idxs = buckets[g].1
    if idxs.length() > 1 {
      changed = true
      sort_idxs(methods, idxs)
      let mut n = 0
      while n < idxs.length() {
        let at = idxs[n]
        if n > 0 || methods[at].moon_name == "" {
          let mut name = methods[at].moon_name +
            "_" +
            ret_token(methods[at].descriptor)
          if n > 1 {
            name = name + "_" + n.to_string()
          }
          methods[at].moon_name = name
        }
        n = n + 1
      }
    }
    g = g + 1
  }
  changed
}

///|
fn sort_idxs(methods : Array[RichMethod], idxs : Array[Int32]) -> Unit {
  let mut i = 1
  while i < idxs.length() {
    let key = idxs[i]
    let mut j = i
    while j > 0 && method_before(methods[key], methods[idxs[j - 1]]) {
      idxs[j] = idxs[j - 1]
      j = j - 1
    }
    idxs[j] = key
    i = i + 1
  }
}

///|
fn method_before(a : RichMethod, b : RichMethod) -> Bool {
  if a.pinned != b.pinned {
    a.pinned
  } else {
    str_cmp(a.descriptor, b.descriptor) < 0
  }
}

///|
fn arg_count(descriptor : String) -> Int32 {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Err(_) => 999
    Ok(desc) => desc.args.length()
  }
}

///|
fn ref_count(descriptor : String) -> Int32 {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Err(_) => 0
    Ok(desc) => {
      let mut n = 0
      let mut i = 0
      while i < desc.args.length() {
        match desc.args[i] {
          Object(_) | Array(_) => n = n + 1
          _ => ()
        }
        i = i + 1
      }
      n
    }
  }
}

///|
fn arg_suffix(descriptor : String, bare : String) -> String {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Err(_) => "bad"
    Ok(desc) => {
      let skip = shared_prefix(desc, bare)
      if desc.args.length() == 0 {
        "noargs"
      } else if skip >= desc.args.length() {
        "ret_" + ret_token(descriptor)
      } else {
        let buf = StringBuilder()
        let mut i = skip
        while i < desc.args.length() {
          if i > skip {
            buf.write_char('_')
          }
          buf.write_string(type_token(desc.args[i]))
          i = i + 1
        }
        buf.to_string()
      }
    }
  }
}

///|
fn shared_prefix(desc : @JniEncode.MethodDesc, bare : String) -> Int32 {
  match @JniEncode.MethodDesc::parse(bare) {
    Err(_) => 0
    Ok(base) => {
      let mut i = 0
      while i < desc.args.length() &&
            i < base.args.length() &&
            type_desc_eq(desc.args[i], base.args[i]) {
        i = i + 1
      }
      i
    }
  }
}

///|
fn type_desc_eq(a : @JniEncode.JType, b : @JniEncode.JType) -> Bool {
  type_desc(a) == type_desc(b)
}

///|
fn ret_token(descriptor : String) -> String {
  match @JniEncode.MethodDesc::parse(descriptor) {
    Err(_) => "bad"
    Ok(desc) => type_token(desc.ret)
  }
}

///|
fn type_token(ty : @JniEncode.JType) -> String {
  match ty {
    Boolean => "bool"
    Byte => "byte"
    Char => "char"
    Short => "short"
    Int => "int"
    Long => "long"
    Float => "float"
    Double => "double"
    Void => "void"
    Object(name) => ident_token(type_leaf(name))
    Array(inner) => "array_" + type_token(inner)
  }
}

///|
fn type_leaf(binary : String) -> String {
  let chars = binary.to_array()
  let mut start = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' || chars[i] == '$' {
      start = i + 1
    }
    i = i + 1
  }
  let buf = StringBuilder()
  while start < chars.length() {
    buf.write_char(chars[start])
    start = start + 1
  }
  buf.to_string()
}

///|
fn ident_token(name : String) -> String {
  let chars = name.to_array()
  let buf = StringBuilder()
  let mut i = 0
  let mut prev_break = true
  while i < chars.length() {
    let c = chars[i]
    if c == '$' || c == '_' || c == '/' {
      if !prev_break {
        buf.write_char('_')
        prev_break = true
      }
    } else if c >= 'A' && c <= 'Z' {
      let prev_lower = i > 0 && chars[i - 1] >= 'a' && chars[i - 1] <= 'z'
      let next_lower = i + 1 < chars.length() &&
        chars[i + 1] >= 'a' &&
        chars[i + 1] <= 'z'
      let prev_upper = i > 0 && chars[i - 1] >= 'A' && chars[i - 1] <= 'Z'
      if !prev_break && (prev_lower || (prev_upper && next_lower)) {
        buf.write_char('_')
      }
      match (c.to_int() + 32).to_char() {
        Some(lower) => buf.write_char(lower)
        None => buf.write_char(c)
      }
      prev_break = false
    } else {
      buf.write_char(c)
      prev_break = false
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn str_cmp(a : String, b : String) -> Int32 {
  let ac = a.to_array()
  let bc = b.to_array()
  let mut i = 0
  let n = if ac.length() < bc.length() { ac.length() } else { bc.length() }
  while i < n {
    if ac[i].to_int() != bc[i].to_int() {
      return ac[i].to_int() - bc[i].to_int()
    }
    i = i + 1
  }
  ac.length() - bc.length()
}
