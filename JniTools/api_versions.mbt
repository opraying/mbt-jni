///|
pub struct ApiFact {
  since : Int
  removed : Int
}

///|
pub struct ApiDb {
  classes : @hashmap.HashMap[String, ApiFact]
  methods : @hashmap.HashMap[String, ApiFact]
  fields : @hashmap.HashMap[String, ApiFact]
}

///|
pub fn ApiDb::empty() -> ApiDb {
  {
    classes: @hashmap.HashMap::HashMap([]),
    methods: @hashmap.HashMap::HashMap([]),
    fields: @hashmap.HashMap::HashMap([]),
  }
}

///|
pub fn ApiDb::class_fact(self : ApiDb, binary : String) -> ApiFact? {
  self.classes.get(binary)
}

///|
pub fn ApiDb::method_fact(self : ApiDb, binary : String, name : String, descriptor : String) -> ApiFact? {
  self.methods.get(binary + "\n" + name + descriptor)
}

///|
pub fn ApiDb::field_fact(self : ApiDb, binary : String, name : String) -> ApiFact? {
  self.fields.get(binary + "\n" + name)
}

///|
/// `api-versions.xml`. A symbol with no `since` inherits the enclosing class.
/// The meth key in the file is `name + descriptor`, with `&lt;` decoded.
pub fn ApiDb::parse(text : String) -> ApiDb {
  let db = ApiDb::empty()
  let chars = text.to_array()
  let mut i = 0
  let mut current = ""
  let mut class_since = 1
  while i < chars.length() {
    if chars[i] != '<' {
      i = i + 1
    } else if i + 1 < chars.length() && (chars[i + 1] == '/' || chars[i + 1] == '!' || chars[i + 1] == '?') {
      if i + 1 < chars.length() && chars[i + 1] == '/' {
        let close = read_name(chars, i + 2)
        if close.0 == "class" {
          current = ""
        }
      }
      i = skip_tag(chars, i)
    } else {
      let name = read_name(chars, i + 1)
      let tag = name.0
      i = name.1
      let attrs = read_attrs(chars, i)
      i = attrs.1
      if tag == "class" {
        match attr_lookup(attrs.0, "name") {
          None => current = ""
          Some(binary) => {
            current = binary
            class_since = attr_int(attrs.0, "since", 1)
            db.classes.set(binary, { since: class_since, removed: attr_int(attrs.0, "removed", 0) })
          }
        }
      } else if tag == "method" && current != "" {
        match attr_lookup(attrs.0, "name") {
          None => ()
          Some(symbol) => {
            let since = attr_int(attrs.0, "since", class_since)
            let removed = attr_int(attrs.0, "removed", 0)
            db.methods.set(current + "\n" + symbol, { since, removed })
          }
        }
      } else if tag == "field" && current != "" {
        match attr_lookup(attrs.0, "name") {
          None => ()
          Some(symbol) => {
            let since = attr_int(attrs.0, "since", class_since)
            let removed = attr_int(attrs.0, "removed", 0)
            db.fields.set(current + "\n" + symbol, { since, removed })
          }
        }
      }
    }
  }
  db
}

///|
fn attr_lookup(attrs : Array[(String, String)], key : String) -> String? {
  let mut i = 0
  while i < attrs.length() {
    if attrs[i].0 == key {
      return Some(attrs[i].1)
    }
    i = i + 1
  }
  None
}

///|
fn attr_int(attrs : Array[(String, String)], key : String, fallback : Int) -> Int {
  match attr_lookup(attrs, key) {
    None => fallback
    Some(text) => parse_int(text, fallback)
  }
}

///|
fn parse_int(text : String, fallback : Int) -> Int {
  let chars = text.to_array()
  if chars.length() == 0 {
    return fallback
  }
  let mut n = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c < '0' || c > '9' {
      return fallback
    }
    n = n * 10 + (c.to_int() - 48)
    i = i + 1
  }
  n
}

///|
fn read_name(chars : Array[Char], start : Int) -> (String, Int) {
  let buf = StringBuilder()
  let mut i = start
  while i < chars.length() {
    let c = chars[i]
    if c == ' ' ||
      c == '\t' ||
      c == '\n' ||
      c == '\r' ||
      c == '>' ||
      c == '/' ||
      c == '=' ||
      c == '"' {
      break
    }
    buf.write_char(c)
    i = i + 1
  }
  (buf.to_string(), i)
}

///|
fn skip_tag(chars : Array[Char], start : Int) -> Int {
  let mut i = start
  while i < chars.length() && chars[i] != '>' {
    i = i + 1
  }
  if i < chars.length() {
    i + 1
  } else {
    i
  }
}

///|
fn read_attrs(chars : Array[Char], start : Int) -> (Array[(String, String)], Int) {
  let attrs : Array[(String, String)] = []
  let mut i = start
  while i < chars.length() && chars[i] != '>' {
    if chars[i] == '/' || chars[i] == ' ' || chars[i] == '\t' || chars[i] == '\n' || chars[i] == '\r' {
      i = i + 1
    } else {
      let key = read_name(chars, i)
      i = key.1
      while i < chars.length() && (chars[i] == ' ' || chars[i] == '=' || chars[i] == '\t') {
        i = i + 1
      }
      if i < chars.length() && chars[i] == '"' {
        let value = read_quoted(chars, i + 1)
        attrs.push((key.0, value.0))
        i = value.1
      }
    }
  }
  if i < chars.length() && chars[i] == '>' {
    i = i + 1
  }
  (attrs, i)
}

///|
fn read_quoted(chars : Array[Char], start : Int) -> (String, Int) {
  let buf = StringBuilder()
  let mut i = start
  while i < chars.length() && chars[i] != '"' {
    if chars[i] == '&' {
      let ent = read_entity(chars, i)
      buf.write_string(ent.0)
      i = ent.1
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  if i < chars.length() {
    i = i + 1
  }
  (buf.to_string(), i)
}

///|
fn read_entity(chars : Array[Char], start : Int) -> (String, Int) {
  let mut i = start + 1
  let buf = StringBuilder()
  while i < chars.length() && chars[i] != ';' && i - start < 8 {
    buf.write_char(chars[i])
    i = i + 1
  }
  if i < chars.length() && chars[i] == ';' {
    i = i + 1
  }
  let name = buf.to_string()
  let text = if name == "lt" {
    "<"
  } else if name == "gt" {
    ">"
  } else if name == "amp" {
    "&"
  } else if name == "quot" {
    "\""
  } else if name == "apos" {
    "'"
  } else {
    "&" + name
  }
  (text, i)
}
