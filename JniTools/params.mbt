///|
/// Parameter names from Android framework sources, keyed by
/// `binary + name + descriptor`. Missing sources fall back to `argN`.
pub struct ParamIndex {
  by_key : @hashmap.HashMap[String, Array[String]]
  nulls : @hashmap.HashMap[String, Array[Int32]]
  docs : @hashmap.HashMap[String, String]
  class_docs : @hashmap.HashMap[String, String]
  /// `owner\nname\narity` -> source descriptors, built on the first miss.
  priv by_arity : @hashmap.HashMap[String, Array[String]]
  /// `name\ndescriptor` -> names when every source owner agrees.
  priv by_sig : @hashmap.HashMap[String, Array[String]]
}

///|
priv struct SrcMethod {
  owner : String
  name : String
  descriptor : String
  params : Array[String]
  ret_null : Int32
  param_null : Array[Int32]
  doc : String
}

///|
pub fn ParamIndex::empty() -> ParamIndex {
  {
    by_key: @hashmap.HashMap::HashMap([]),
    nulls: @hashmap.HashMap::HashMap([]),
    docs: @hashmap.HashMap::HashMap([]),
    class_docs: @hashmap.HashMap::HashMap([]),
    by_arity: @hashmap.HashMap::HashMap([]),
    by_sig: @hashmap.HashMap::HashMap([]),
  }
}

///|
pub fn ParamIndex::insert(
  self : ParamIndex,
  key : String,
  names : Array[String],
) -> Unit {
  self.by_key.set(key, names)
}

///|
pub fn ParamIndex::insert_null(
  self : ParamIndex,
  key : String,
  kinds : Array[Int32],
) -> Unit {
  self.nulls.set(key, kinds)
}

///|
pub fn ParamIndex::insert_doc(
  self : ParamIndex,
  key : String,
  doc : String,
) -> Unit {
  if doc != "" {
    self.docs.set(key, doc)
  }
}

///|
pub fn ParamIndex::insert_class_doc(
  self : ParamIndex,
  owner : String,
  doc : String,
) -> Unit {
  if doc != "" {
    self.class_docs.set(owner, doc)
  }
}

///|
pub fn ParamIndex::null_rows(
  self : ParamIndex,
) -> Array[(String, Array[Int32])] {
  self.nulls.to_array()
}

///|
pub fn ParamIndex::doc_rows(self : ParamIndex) -> Array[(String, String)] {
  self.docs.to_array()
}

///|
pub fn ParamIndex::class_doc_rows(self : ParamIndex) -> Array[(String, String)] {
  self.class_docs.to_array()
}

///|
pub fn ParamIndex::doc(
  self : ParamIndex,
  owner : String,
  name : String,
  descriptor : String,
) -> String {
  match self.docs.get(owner + "\n" + name + "\n" + arg_descriptor(descriptor)) {
    Some(d) => d
    None =>
      match self.near_key(owner, name, descriptor) {
        Some(k) => self.docs.get(k).unwrap_or("")
        None => ""
      }
  }
}

///|
pub fn ParamIndex::class_doc(self : ParamIndex, owner : String) -> String {
  match self.class_docs.get(owner) {
    Some(d) => d
    None => ""
  }
}

///|
pub fn ParamIndex::source_null(
  self : ParamIndex,
  owner : String,
  name : String,
  descriptor : String,
) -> Array[Int32]? {
  self.nulls.get(owner + "\n" + name + "\n" + arg_descriptor(descriptor))
}

///|
pub fn ParamIndex::rows(self : ParamIndex) -> Array[(String, Array[String])] {
  self.by_key.to_array()
}

///|
pub fn ParamIndex::lookup(
  self : ParamIndex,
  owner : String,
  name : String,
  descriptor : String,
) -> Array[String]? {
  let key = owner + "\n" + name + "\n" + arg_descriptor(descriptor)
  match self.by_key.get(key) {
    Some(hit) => Some(hit)
    None =>
      match self.near_key(owner, name, descriptor) {
        Some(k) => self.by_key.get(k)
        None => self.same_signature(name, descriptor)
      }
  }
}

///|
/// Names for a method no source declares on `owner` (hidden
/// `BaseRecordingCanvas`, package-private `AbstractStringBuilder`): the
/// names every other source declaration of the same name and descriptor
/// uses (`Canvas.drawArc`, `CharSequence.charAt`). Not for constructors,
/// and only when all of them agree.
fn ParamIndex::same_signature(
  self : ParamIndex,
  name : String,
  descriptor : String,
) -> Array[String]? {
  if name == "<init>" {
    return None
  }
  if self.by_sig.length() == 0 && self.by_key.length() > 0 {
    let conflict : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
    self.by_key.each(fn(key, names) {
      let parts : Array[String] = key
        .split("\n")
        .map(v => v.to_owned())
        .collect()
      if parts.length() == 3 && parts[1] != "<init>" {
        let skey = parts[1] + "\n" + parts[2]
        match self.by_sig.get(skey) {
          None => if conflict.get(skey) is None { self.by_sig.set(skey, names) }
          Some(have) =>
            if have != names {
              self.by_sig.remove(skey)
              conflict.set(skey, true)
            }
        }
      }
    })
  }
  self.by_sig.get(name + "\n" + arg_descriptor(descriptor))
}

///|
/// Exact `owner + name + descriptor` source names only.
pub fn ParamIndex::lookup_exact(
  self : ParamIndex,
  owner : String,
  name : String,
  descriptor : String,
) -> Array[String]? {
  self.by_key.get(owner + "\n" + name + "\n" + arg_descriptor(descriptor))
}

///|
/// The source key whose descriptor was mis-resolved from source text but
/// still matches `descriptor`: same owner, name and arity, and every
/// argument agrees on array depth and primitive kind, with references
/// agreeing on their simple class name (`LayoutParams` resolved in the
/// wrong package, `Alignment` nested in another class) or the source side
/// being an erased type variable. Used only when exactly one source
/// method matches.
fn ParamIndex::near_key(
  self : ParamIndex,
  owner : String,
  name : String,
  descriptor : String,
) -> String? {
  if self.by_arity.length() == 0 && self.by_key.length() > 0 {
    self.by_key.each(fn(key, _) {
      let parts : Array[String] = key
        .split("\n")
        .map(v => v.to_owned())
        .collect()
      if parts.length() == 3 {
        let akey = parts[0] +
          "\n" +
          parts[1] +
          "\n" +
          desc_args(parts[2]).length().to_string()
        match self.by_arity.get(akey) {
          Some(list) => list.push(parts[2])
          None => self.by_arity.set(akey, [parts[2]])
        }
      }
    })
  }
  let want = desc_args(arg_descriptor(descriptor))
  match
    self.by_arity.get(owner + "\n" + name + "\n" + want.length().to_string()) {
    None => None
    Some(cands) => {
      let hits = cands.filter(src => {
        let have = desc_args(src)
        if have.length() != want.length() {
          return false
        }
        for i in 0..<have.length() {
          if !arg_agrees(have[i], want[i]) {
            return false
          }
        }
        true
      })
      if hits.length() == 1 {
        Some(owner + "\n" + name + "\n" + hits[0])
      } else {
        None
      }
    }
  }
}

///|
/// Field descriptors of a `(..)` argument list.
fn desc_args(descriptor : String) -> Array[String] {
  let chars = descriptor.to_array()
  let out : Array[String] = []
  let mut i = 1
  while i < chars.length() && chars[i] != ')' {
    let start = i
    while i < chars.length() && chars[i] == '[' {
      i = i + 1
    }
    if i < chars.length() && chars[i] == 'L' {
      while i < chars.length() && chars[i] != ';' {
        i = i + 1
      }
    }
    i = i + 1
    let stop = if i < chars.length() { i } else { chars.length() }
    out.push(chars_between(chars, start, stop))
  }
  out
}

///|
fn arg_agrees(src : String, real : String) -> Bool {
  if src == real {
    return true
  }
  let a = src.to_array()
  let b = real.to_array()
  let mut i = 0
  while i < a.length() && i < b.length() && a[i] == '[' && b[i] == '[' {
    i = i + 1
  }
  if i >= a.length() || i >= b.length() || a[i] != 'L' || b[i] != 'L' {
    return false
  }
  let sa = chars_between(a, i + 1, a.length() - 1)
  let sb = chars_between(b, i + 1, b.length() - 1)
  if sa == "java/lang/Object" || sb == "java/lang/Object" {
    // An erased type variable (`E`, `T`, `Params`) matches any reference.
    return true
  }
  simple_of(sa) == simple_of(sb)
}

///|
fn simple_of(binary : String) -> String {
  let chars = binary.to_array()
  let mut start = 0
  let mut k = 0
  while k < chars.length() {
    if chars[k] == '/' || chars[k] == '$' {
      start = k + 1
    }
    k = k + 1
  }
  chars_between(chars, start, chars.length())
}

///|
fn arg_descriptor(descriptor : String) -> String {
  let chars = descriptor.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    buf.write_char(chars[i])
    if chars[i] == ')' {
      break
    }
    i = i + 1
  }
  buf.to_string()
}

///|
pub fn ParamIndex::add_source(
  self : ParamIndex,
  binary : String,
  text : String,
) -> Unit {
  let (found, cdocs) = scan_java(binary, text)
  let mut i = 0
  while i < cdocs.length() {
    self.insert_class_doc(cdocs[i].0, cdocs[i].1)
    i = i + 1
  }
  i = 0
  while i < found.length() {
    let item = found[i]
    let key = item.owner + "\n" + item.name + "\n" + item.descriptor
    self.by_key.set(key, item.params)
    let kinds : Array[Int32] = [item.ret_null]
    let mut j = 0
    while j < item.param_null.length() {
      kinds.push(item.param_null[j])
      j = j + 1
    }
    self.nulls.set(key, kinds)
    if item.doc != "" {
      self.docs.set(key, item.doc)
    }
    i = i + 1
  }
}

///|
fn scan_java(
  binary : String,
  text : String,
) -> (Array[SrcMethod], Array[(String, String)]) {
  let clean = strip_java_comments(text)
  let pkg = read_package(clean)
  let imports = read_imports(clean)
  let chars = text.to_array()
  let out : Array[SrcMethod] = []
  let cdocs : Array[(String, String)] = []
  let mut i = 0
  let mut brace = 0
  let class_brace : Array[Int32] = []
  let class_names : Array[String] = []
  let mut owner = binary
  let mut pending = 0
  let mut pending_doc = ""
  while i < chars.length() {
    let c = chars[i]
    if c == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      while i < chars.length() && chars[i] != '\n' {
        i = i + 1
      }
    } else if c == '/' && i + 1 < chars.length() && chars[i + 1] == '*' {
      let is_javadoc = i + 2 < chars.length() &&
        chars[i + 2] == '*' &&
        !(i + 3 < chars.length() && chars[i + 3] == '/')
      let doc_start = if is_javadoc { i + 3 } else { i + 2 }
      i = i + 2
      while i + 1 < chars.length() && !(chars[i] == '*' && chars[i + 1] == '/') {
        i = i + 1
      }
      if is_javadoc && i > doc_start {
        let cleaned = clean_javadoc(chars, doc_start, i)
        if cleaned != "" {
          pending_doc = cleaned
        }
      }
      i = i + 2
    } else if c == '{' || c == ';' {
      pending = 0
      pending_doc = ""
      if c == '{' {
        brace = brace + 1
      }
      i = i + 1
    } else if c == '}' {
      pending = 0
      pending_doc = ""
      brace = brace - 1
      while class_brace.length() > 0 &&
            brace <= class_brace[class_brace.length() - 1] {
        ignore(class_brace.pop())
        ignore(class_names.pop())
      }
      owner = current_owner(binary, class_names)
      i = i + 1
    } else if c == '"' || c == '\'' {
      i = skip_java_string(chars, i)
    } else if c == '@' {
      let ann = read_null_ann(chars, i)
      if ann.0 != 0 {
        pending = prefer_src_null(pending, ann.0)
      }
      i = ann.1
    } else if is_ident_start(c) {
      let ident = read_ident_at(chars, i)
      let word = ident.0
      i = ident.1
      if word == "class" || word == "interface" || word == "enum" {
        let next = skip_space(chars, i)
        if next < chars.length() && is_ident_start(chars[next]) {
          let id = read_ident_at(chars, next)
          class_names.push(id.0)
          class_brace.push(brace)
          i = id.1
          owner = current_owner(binary, class_names)
          if pending_doc != "" {
            cdocs.push((owner, pending_doc))
            pending_doc = ""
          }
        }
      } else if class_brace.length() > 0 &&
        brace == class_brace[class_brace.length() - 1] + 1 &&
        !is_stmt_word(word) {
        let next = skip_space(chars, i)
        if next < chars.length() && chars[next] == '(' {
          let parsed = parse_params(
            chars,
            next + 1,
            pkg,
            imports,
            binary,
            class_names,
          )
          if parsed.0 {
            let stored = if class_names.length() > 0 &&
              word == class_names[class_names.length() - 1] {
              "<init>"
            } else {
              word
            }
            out.push({
              owner,
              name: stored,
              descriptor: parsed.1,
              params: parsed.2,
              ret_null: pending,
              param_null: parsed.4,
              doc: pending_doc,
            })
            pending = 0
            pending_doc = ""
          }
          i = parsed.3
        }
      }
    } else {
      i = i + 1
    }
  }
  (out, cdocs)
}

///|
fn clean_javadoc(chars : Array[Char], start : Int32, end : Int32) -> String {
  let out = StringBuilder()
  let mut i = start
  let mut line_start = true
  let mut last_space = true
  let mut out_len = 0
  while i < end {
    let c = chars[i]
    if c == '\r' {
      i = i + 1
      continue
    }
    if c == '\n' {
      line_start = true
      if !last_space && out_len > 0 {
        out.write_char(' ')
        out_len = out_len + 1
        last_space = true
      }
      i = i + 1
      continue
    }
    if line_start {
      if c == ' ' || c == '\t' || c == '*' {
        i = i + 1
        continue
      }
      if c == '@' {
        // Block tag (@param, @return, @hide, @deprecated, etc.) ends summary.
        break
      }
      line_start = false
    }
    if c == '{' && i + 1 < end && chars[i + 1] == '@' {
      // Inline tag: {@code X}, {@link Foo#bar}, {@literal X}
      let mut j = i + 2
      while j < end &&
            chars[j] != ' ' &&
            chars[j] != '\t' &&
            chars[j] != '}' &&
            chars[j] != '\n' {
        j = j + 1
      }
      while j < end && (chars[j] == ' ' || chars[j] == '\t') {
        j = j + 1
      }
      let mut k = j
      while k < end && chars[k] != '}' && chars[k] != '\n' {
        k = k + 1
      }
      if k > j {
        out.write_char('`')
        out_len = out_len + 1
        let mut m = j
        while m < k && out_len < 220 {
          out.write_char(chars[m])
          out_len = out_len + 1
          m = m + 1
        }
        out.write_char('`')
        out_len = out_len + 1
        last_space = false
      }
      i = if k < end && chars[k] == '}' { k + 1 } else { k }
      continue
    }
    if c == '<' {
      // Strip simple HTML tags (<p>, <code>, <a>, etc.); break paragraph on <p>.
      let mut j = i + 1
      while j < end && chars[j] != '>' && chars[j] != '\n' {
        j = j + 1
      }
      if j < end && chars[j] == '>' {
        if i + 2 == j &&
          (chars[i + 1] == 'p' || chars[i + 1] == 'P') &&
          out_len > 0 {
          break
        }
        i = j + 1
        continue
      }
    }
    if c == ' ' || c == '\t' {
      if out_len >= 180 {
        break
      }
      if !last_space && out_len > 0 {
        out.write_char(' ')
        out_len = out_len + 1
        last_space = true
      }
    } else {
      out.write_char(c)
      out_len = out_len + 1
      last_space = false
      if c == '.' &&
        out_len >= 20 &&
        (
          i + 1 >= end ||
          chars[i + 1] == ' ' ||
          chars[i + 1] == '\n' ||
          chars[i + 1] == '\r' ||
          chars[i + 1] == '\t'
        ) {
        break
      }
    }
    i = i + 1
  }
  let res = trim(out.to_string())
  if starts_with(res, "@hide") {
    ""
  } else {
    res
  }
}

///|
fn current_owner(binary : String, names : Array[String]) -> String {
  if names.length() == 0 {
    return binary
  }
  let top = names[names.length() - 1]
  if ends_with(binary, "/" + top) ||
    ends_with(binary, "$" + top) ||
    binary == top {
    return binary
  }
  if names.length() == 1 {
    binary + "$" + top
  } else {
    let buf = StringBuilder()
    buf.write_string(binary)
    let mut i = 1
    while i < names.length() {
      buf.write_char('$')
      buf.write_string(names[i])
      i = i + 1
    }
    buf.to_string()
  }
}

///|
fn is_stmt_word(word : String) -> Bool {
  word == "if" ||
  word == "for" ||
  word == "while" ||
  word == "switch" ||
  word == "catch" ||
  word == "synchronized" ||
  word == "return" ||
  word == "throw" ||
  word == "new" ||
  word == "else"
}

///|
fn parse_params(
  chars : Array[Char],
  start : Int32,
  pkg : String,
  imports : Array[String],
  binary : String,
  class_names : Array[String],
) -> (Bool, String, Array[String], Int32, Array[Int32]) {
  let names : Array[String] = []
  let types : Array[String] = []
  let nulls : Array[Int32] = []
  let mut i = start
  let mut depth = 1
  let mut angle = 0
  let mut buf = StringBuilder()
  while i < chars.length() && depth > 0 {
    let c = chars[i]
    if c == '(' {
      depth = depth + 1
      buf.write_char(c)
      i = i + 1
    } else if c == ')' && angle == 0 {
      depth = depth - 1
      if depth == 0 {
        push_param(
          buf.to_string(),
          pkg,
          imports,
          binary,
          class_names,
          types,
          names,
          nulls,
        )
        i = i + 1
        break
      }
      buf.write_char(c)
      i = i + 1
    } else if c == '<' && depth == 1 {
      // Generic brackets only at the parameter level: annotation arguments
      // (`@IntRange(to = (1 << SHIFT) - 1)`) hold shift operators.
      angle = angle + 1
      buf.write_char(c)
      i = i + 1
    } else if c == '>' && angle > 0 && depth == 1 {
      angle = angle - 1
      buf.write_char(c)
      i = i + 1
    } else if (c == '"' || c == '\'') && depth > 1 {
      // A string in an annotation argument may hold parentheses.
      let end = skip_java_string(chars, i)
      for k in i..<end {
        buf.write_char(chars[k])
      }
      i = end
    } else if c == ',' && depth == 1 && angle == 0 {
      push_param(
        buf.to_string(),
        pkg,
        imports,
        binary,
        class_names,
        types,
        names,
        nulls,
      )
      buf = StringBuilder()
      i = i + 1
    } else {
      buf.write_char(c)
      i = i + 1
    }
  }
  if names.length() != types.length() {
    return (false, "", [], i, [])
  }
  let desc = StringBuilder()
  desc.write_char('(')
  let mut n = 0
  while n < types.length() {
    desc.write_string(types[n])
    n = n + 1
  }
  desc.write_string(")")
  (true, desc.to_string(), names, i, nulls)
}

///|
fn push_param(
  raw : String,
  pkg : String,
  imports : Array[String],
  binary : String,
  class_names : Array[String],
  types : Array[String],
  names : Array[String],
  nulls : Array[Int32],
) -> Unit {
  let text = trim(raw)
  if text.length() == 0 {
    return
  }
  // The name is the last identifier; everything before it (generics,
  // arrays, varargs included) is the type. Annotations and `final` go first.
  let chars = strip_param_noise(text).to_array()
  let mut end = chars.length()
  while end > 0 && !is_ident_char(chars[end - 1]) {
    end = end - 1
  }
  let mut start = end
  while start > 0 && is_ident_char(chars[start - 1]) {
    start = start - 1
  }
  if start == end || start == 0 {
    return
  }
  let pname = safe_ident(chars_between(chars, start, end))
  // C-style `char value[]`: brackets after the name belong to the type.
  let tail = chars_between(chars, end, chars.length())
  let ty = trim(chars_between(chars, 0, start)) + tail
  if ty.length() == 0 {
    return
  }
  types.push(erase_type(ty, pkg, imports, binary, class_names))
  names.push(pname)
  nulls.push(param_null_kind(text))
}

///|
fn chars_between(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut i = start
  while i < end {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
/// Drop annotations (`@NonNull`, `@IntRange(from = 0)`) and the `final`
/// modifier from one parameter declaration.
fn strip_param_noise(text : String) -> String {
  let chars = text.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '@' {
      i = skip_annotation(chars, i)
    } else if is_ident_start(chars[i]) {
      let id = read_ident_at(chars, i)
      if id.0 != "final" {
        buf.write_string(id.0)
      }
      i = id.1
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  buf.to_string()
}

///|
fn erase_type(
  raw : String,
  pkg : String,
  imports : Array[String],
  binary : String,
  class_names : Array[String],
) -> String {
  let chars = raw.to_array()
  let mut dims = 0
  let mut varargs = false
  let buf = StringBuilder()
  let mut i = 0
  let mut angle = 0
  while i < chars.length() {
    if chars[i] == '<' {
      angle = angle + 1
    } else if chars[i] == '>' && angle > 0 {
      angle = angle - 1
    } else if angle == 0 && chars[i] == '[' {
      dims = dims + 1
    } else if angle == 0 &&
      chars[i] == '.' &&
      i + 2 < chars.length() &&
      chars[i + 1] == '.' &&
      chars[i + 2] == '.' {
      varargs = true
      i = i + 2
    } else if angle == 0 &&
      chars[i] != ']' &&
      chars[i] != ' ' &&
      chars[i] != '\t' &&
      chars[i] != '\n' {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  if varargs {
    dims = dims + 1
  }
  let base = trim(buf.to_string())
  let erased = erase_base(base, pkg, imports, binary, class_names)
  let out = StringBuilder()
  let mut d = 0
  while d < dims {
    out.write_char('[')
    d = d + 1
  }
  out.write_string(erased)
  out.to_string()
}

///|
fn erase_base(
  base : String,
  pkg : String,
  imports : Array[String],
  binary : String,
  class_names : Array[String],
) -> String {
  if base == "boolean" ||
    base == "byte" ||
    base == "char" ||
    base == "short" ||
    base == "int" ||
    base == "long" ||
    base == "float" ||
    base == "double" ||
    base == "void" {
    if base == "boolean" {
      "Z"
    } else if base == "byte" {
      "B"
    } else if base == "char" {
      "C"
    } else if base == "short" {
      "S"
    } else if base == "int" {
      "I"
    } else if base == "long" {
      "J"
    } else if base == "float" {
      "F"
    } else if base == "double" {
      "D"
    } else {
      "V"
    }
  } else {
    "L" + java_binary_name(base, pkg, imports, binary, class_names) + ";"
  }
}

///|
fn java_binary_name(
  name : String,
  pkg : String,
  imports : Array[String],
  binary : String,
  class_names : Array[String],
) -> String {
  if name.contains(".") {
    let segs = split_dots(name)
    if segs.length() > 0 && is_upper_start(segs[0]) {
      // `Map.Entry`: resolve the outer simple name, nest the rest.
      let outer = java_binary_name(segs[0], pkg, imports, binary, class_names)
      let buf = StringBuilder()
      buf.write_string(outer)
      let mut k = 1
      while k < segs.length() {
        buf.write_char('$')
        buf.write_string(segs[k])
        k = k + 1
      }
      return buf.to_string()
    }
    return dotted_to_binary(name)
  }
  let mut i = 0
  while i < imports.length() {
    let item = imports[i]
    if ends_with(item, "." + name) {
      return dotted_to_binary(item)
    }
    i = i + 1
  }
  if is_type_var(name) && !list_has(class_names, name) {
    return "java/lang/Object"
  }
  if class_names.length() > 0 && name == class_names[class_names.length() - 1] {
    return current_owner(binary, class_names)
  }
  let mut inner = false
  i = 0
  while i < class_names.length() {
    if class_names[i] == name {
      inner = true
    }
    i = i + 1
  }
  if inner || name == "BufferType" {
    return binary + "$" + name
  }
  if pkg != "" &&
    name != "String" &&
    name != "Object" &&
    name != "CharSequence" &&
    name != "Class" {
    return dots_to_slashes(pkg) + "/" + name
  }
  "java/lang/" + name
}

///|
fn split_dots(name : String) -> Array[String] {
  let out : Array[String] = []
  for seg in name.split(".") {
    out.push(seg.to_owned())
  }
  out
}

///|
fn is_upper_start(seg : String) -> Bool {
  seg.length() > 0 && seg[0] >= 'A' && seg[0] <= 'Z'
}

///|
/// `android.view.View.OnClickListener` -> `android/view/View$OnClickListener`:
/// lower-case segments are the package, the first upper-case one the outer
/// class, later ones nested classes.
fn dotted_to_binary(name : String) -> String {
  let segs = split_dots(name)
  let buf = StringBuilder()
  let mut in_class = false
  let mut k = 0
  while k < segs.length() {
    if k > 0 {
      buf.write_char(if in_class { '$' } else { '/' })
    }
    buf.write_string(segs[k])
    if is_upper_start(segs[k]) {
      in_class = true
    }
    k = k + 1
  }
  buf.to_string()
}

///|
/// Generic type variables (`E`, `T`, `K`, `V`, `T1`) erase to `Object`.
/// Bounded ones (`<T extends View>`) are not seen here and keep the miss.
fn is_type_var(name : String) -> Bool {
  if name.length() == 0 || name.length() > 2 || !is_upper_start(name) {
    return false
  }
  name.length() == 1 ||
  (name[1] >= '0' && name[1] <= '9') ||
  (name[1] >= 'A' && name[1] <= 'Z')
}

///|
fn read_package(text : String) -> String {
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() {
    if is_ident_start(chars[i]) {
      let id = read_ident_at(chars, i)
      if id.0 == "package" {
        let rest = skip_space(chars, id.1)
        let buf = StringBuilder()
        let mut j = rest
        while j < chars.length() && chars[j] != ';' {
          buf.write_char(chars[j])
          j = j + 1
        }
        return trim(buf.to_string())
      }
      i = id.1
    } else {
      i = i + 1
    }
  }
  ""
}

///|
fn read_imports(text : String) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let mut i = 0
  while i < chars.length() {
    if is_ident_start(chars[i]) {
      let id = read_ident_at(chars, i)
      if id.0 == "import" {
        let rest = skip_space(chars, id.1)
        let buf = StringBuilder()
        let mut j = rest
        while j < chars.length() && chars[j] != ';' {
          if chars[j] != ' ' {
            buf.write_char(chars[j])
          }
          j = j + 1
        }
        let line = buf.to_string()
        if !ends_with(line, ".*") && !starts_with(line, "static ") {
          out.push(line)
        }
      }
      i = id.1
    } else {
      i = i + 1
    }
  }
  out
}

///|
fn strip_java_comments(text : String) -> String {
  let chars = text.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      while i < chars.length() && chars[i] != '\n' {
        i = i + 1
      }
    } else if chars[i] == '/' && i + 1 < chars.length() && chars[i + 1] == '*' {
      i = i + 2
      while i + 1 < chars.length() && !(chars[i] == '*' && chars[i + 1] == '/') {
        i = i + 1
      }
      i = i + 2
    } else if chars[i] == '"' || chars[i] == '\'' {
      let end = skip_java_string(chars, i)
      while i < end && i < chars.length() {
        buf.write_char(chars[i])
        i = i + 1
      }
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  buf.to_string()
}

///|
fn skip_java_string(chars : Array[Char], start : Int32) -> Int32 {
  let quote = chars[start]
  let mut i = start + 1
  while i < chars.length() {
    if chars[i] == '\\' {
      i = i + 2
    } else if chars[i] == quote {
      return i + 1
    } else {
      i = i + 1
    }
  }
  i
}

///|
fn prefer_src_null(have : Int32, next : Int32) -> Int32 {
  if next == 2 || have == 0 {
    next
  } else {
    have
  }
}

///|
fn ann_kind(name : String) -> Int32 {
  if name == "NonNull" || name == "RecentlyNonNull" {
    1
  } else if name == "Nullable" || name == "RecentlyNullable" {
    2
  } else {
    0
  }
}

///|
fn read_null_ann(chars : Array[Char], start : Int32) -> (Int32, Int32) {
  let mut i = start + 1
  let buf = StringBuilder()
  while i < chars.length() && (is_ident_char(chars[i]) || chars[i] == '.') {
    buf.write_char(chars[i])
    i = i + 1
  }
  let full = buf.to_string()
  let leaf = type_leaf(full)
  let next = skip_space(chars, i)
  if next < chars.length() && chars[next] == '(' {
    i = skip_annotation(chars, start)
  }
  (ann_kind(leaf), i)
}

///|
fn param_null_kind(text : String) -> Int32 {
  let chars = text.to_array()
  let mut kind = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '@' {
      let ann = read_null_ann(chars, i)
      if ann.0 != 0 {
        kind = prefer_src_null(kind, ann.0)
      }
      i = ann.1
    } else {
      i = i + 1
    }
  }
  kind
}

///|
fn skip_annotation(chars : Array[Char], start : Int32) -> Int32 {
  let mut i = start + 1
  while i < chars.length() && (is_ident_char(chars[i]) || chars[i] == '.') {
    i = i + 1
  }
  let next = skip_space(chars, i)
  if next < chars.length() && chars[next] == '(' {
    let mut depth = 0
    i = next
    while i < chars.length() {
      if chars[i] == '(' {
        depth = depth + 1
      } else if chars[i] == ')' {
        depth = depth - 1
        if depth == 0 {
          return i + 1
        }
      }
      i = i + 1
    }
  }
  i
}

///|
fn skip_space(chars : Array[Char], start : Int32) -> Int32 {
  let mut i = start
  while i < chars.length() {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      i = i + 1
    } else {
      break
    }
  }
  i
}

///|
fn read_ident_at(chars : Array[Char], start : Int32) -> (String, Int32) {
  let buf = StringBuilder()
  let mut i = start
  while i < chars.length() && is_ident_char(chars[i]) {
    buf.write_char(chars[i])
    i = i + 1
  }
  (buf.to_string(), i)
}

///|
fn is_ident_start(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' || c == '$'
}

///|
fn is_ident_char(c : Char) -> Bool {
  is_ident_start(c) || (c >= '0' && c <= '9')
}

///|
pub fn safe_ident(name : String) -> String {
  let bare = snake(name)
  if is_moon_keyword(bare) {
    bare + "_"
  } else {
    bare
  }
}

///|
fn is_moon_keyword(name : String) -> Bool {
  name == "type" ||
  name == "constructor" ||
  name == "self" ||
  name == "match" ||
  name == "if" ||
  name == "else" ||
  name == "while" ||
  name == "for" ||
  name == "loop" ||
  name == "break" ||
  name == "continue" ||
  name == "return" ||
  name == "fn" ||
  name == "let" ||
  name == "mut" ||
  name == "pub" ||
  name == "priv" ||
  name == "struct" ||
  name == "enum" ||
  name == "trait" ||
  name == "impl" ||
  name == "raise" ||
  name == "try" ||
  name == "catch" ||
  name == "test" ||
  name == "async" ||
  name == "await" ||
  name == "true" ||
  name == "false" ||
  name == "as" ||
  name == "is" ||
  name == "and" ||
  name == "or" ||
  name == "not" ||
  name == "where" ||
  name == "local" ||
  name == "include" ||
  name == "use" ||
  name == "in" ||
  name == "super" ||
  name == "package" ||
  name == "import" ||
  name == "extern" ||
  name == "const" ||
  name == "default" ||
  name == "args" ||
  name == "to_string" ||
  name == "output" ||
  name == "equal" ||
  name == "hash" ||
  name == "hash_combine" ||
  name == "not_equal" ||
  name == "resume" ||
  name == "yield" ||
  name == "extend" ||
  name == "namespace" ||
  name == "method" ||
  name == "opaque" ||
  name == "ref" ||
  name == "with" ||
  name == "move" ||
  name == "alias" ||
  name == "defer" ||
  name == "derive" ||
  name == "suberror" ||
  name == "using" ||
  name == "readonly" ||
  name == "noraise" ||
  name == "enum" ||
  name == "declare" ||
  name == "module" ||
  name == "guard" ||
  name == "throw" ||
  name == "override"
}

///|
fn StringBuilder::length(self : StringBuilder) -> Int32 {
  self.to_string().length()
}
