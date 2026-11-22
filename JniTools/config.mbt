///|
/// Subset of `translation-config.toml`: tables `package`, `skip`, `rename`,
/// `overload`, plus a top-level `min_sdk`. Keys and values are strings.
/// `skip.class` may be an array of binary names.
pub struct TransConfig {
  packages : @hashmap.HashMap[String, String]
  skip : @hashmap.HashMap[String, Int]
  rename : @hashmap.HashMap[String, String]
  overload : @hashmap.HashMap[String, String]
  nonnull : @hashmap.HashMap[String, Int]
  /// `[subclass]`: class binary name to the extra method names its
  /// generated Java subclass overrides (abstract methods always are).
  subclass : @hashmap.HashMap[String, Array[String]]
  /// `[subclass_manual]`: concrete void methods opted out of auto-calling
  /// `super` before MoonBit (`call_super: false`, default calls `super_<key>`).
  subclass_manual : @hashmap.HashMap[String, Array[String]]
  /// `[subclass_interfaces]`: extra Java interfaces implemented by the stub.
  subclass_interfaces : @hashmap.HashMap[String, Array[String]]
  /// `[subclass_methods]`: custom synthetic Java stub methods (with optional
  /// `@Annotation` entries) added to the stub class and `TraitImpl`.
  subclass_methods : @hashmap.HashMap[String, Array[String]]
  mut min_sdk : Int
  mut layers : Array[String]
}

///|
pub fn TransConfig::empty() -> TransConfig {
  {
    packages: @hashmap.HashMap::HashMap([]),
    skip: @hashmap.HashMap::HashMap([]),
    rename: @hashmap.HashMap::HashMap([]),
    overload: @hashmap.HashMap::HashMap([]),
    nonnull: @hashmap.HashMap::HashMap([]),
    subclass: @hashmap.HashMap::HashMap([]),
    subclass_manual: @hashmap.HashMap::HashMap([]),
    subclass_interfaces: @hashmap.HashMap::HashMap([]),
    subclass_methods: @hashmap.HashMap::HashMap([]),
    min_sdk: 1,
    layers: [
      "java/lang",
      "android/util",
      "android/os",
      "android/graphics",
      "android/content",
      "android/view",
      "android/widget",
      "android/app",
    ],
  }
}

///|
pub fn TransConfig::has_subclass(self : TransConfig, binary : String) -> Bool {
  self.subclass.contains(binary) ||
  self.subclass_manual.contains(binary) ||
  self.subclass_interfaces.contains(binary) ||
  self.subclass_methods.contains(binary)
}

///|
pub fn TransConfig::skips(self : TransConfig, binary : String) -> Bool {
  self.skip.contains(binary)
}

///|
pub fn TransConfig::overload_name(self : TransConfig, owner : String, name : String, descriptor : String) -> String? {
  self.overload.get(owner + " " + name + " " + descriptor)
}

///|
pub fn TransConfig::forces_nonnull(
  self : TransConfig,
  owner : String,
  name : String,
  descriptor : String,
) -> Bool {
  self.nonnull.contains(owner + " " + name + " " + descriptor)
}

///|
pub fn TransConfig::package_name(self : TransConfig, pkg : String) -> String {
  let slash = dots_to_slashes(pkg)
  match self.packages.get(slash) {
    Some(name) => name
    None =>
      match self.packages.get(slashes_to_dots(slash)) {
        Some(name) => name
        None => default_package(slash)
      }
  }
}

///|
pub fn TransConfig::type_name(self : TransConfig, binary : String) -> String {
  match self.rename.get(binary) {
    Some(name) => name
    None => {
      let simple = moon_simple_name(binary)
      // MoonBit's reserved builtin type names (`kotlin.Unit`,
      // `kotlin.Result`, `kotlin.Array`): prefix with `J` like `JString`.
      if reserved_type_names.contains(simple) { "J" + simple } else { simple }
    }
  }
}

///|
let reserved_type_names : Array[String] = [
  "Unit", "Bool", "Byte", "Char", "Int", "Int16", "Int64", "UInt", "UInt16", "UInt64",
  "Float", "Double", "String", "Bytes", "FixedArray", "Option", "Result", "Error", "Self",
]

///|
pub fn TransConfig::parse(text : String) -> TransConfig {
  let config = TransConfig::empty()
  let lines = split_lines(text)
  let mut table = ""
  let mut i = 0
  while i < lines.length() {
    let line = trim(lines[i])
    if line.length() == 0 || starts_with(line, "#") {
      i = i + 1
    } else if starts_with(line, "[") && ends_with(line, "]") {
      table = slice_between(line, 1, line.length() - 1)
      i = i + 1
    } else {
      let parts = split_eq(line)
      if parts.length() == 2 {
        let key = unquote(trim(parts[0]))
        let raw = trim(parts[1])
        if table == "" && key == "min_sdk" {
          config.min_sdk = parse_toml_int(raw, 1)
        } else if table == "package" {
          config.packages.set(dots_to_slashes(key), unquote(raw))
        } else if table == "rename" {
          config.rename.set(key, unquote(raw))
        } else if table == "overload" {
          config.overload.set(key, unquote(raw))
        } else if table == "nonnull" {
          config.nonnull.set(key, 1)
        } else if table == "subclass" {
          config.subclass.set(key, parse_string_array(raw))
        } else if table == "subclass_manual" {
          config.subclass_manual.set(key, parse_string_array(raw))
        } else if table == "subclass_interfaces" {
          config.subclass_interfaces.set(key, parse_string_array(raw))
        } else if table == "subclass_methods" {
          config.subclass_methods.set(key, parse_string_array(raw))
        } else if table == "skip" && key == "class" {
          let names = parse_string_array(raw)
          let mut j = 0
          while j < names.length() {
            config.skip.set(names[j], 1)
            j = j + 1
          }
        } else if table == "layer" && key == "order" {
          let names = parse_string_array(raw)
          let slashed : Array[String] = []
          let mut j = 0
          while j < names.length() {
            slashed.push(dots_to_slashes(names[j]))
            j = j + 1
          }
          config.layers = slashed
        } else if table == "skip" {
          config.skip.set(key, 1)
        }
      }
      i = i + 1
    }
  }
  config
}

///|
fn parse_toml_int(text : String, fallback : Int) -> Int {
  let chars = unquote(text).to_array()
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
fn parse_string_array(raw : String) -> Array[String] {
  let chars = raw.to_array()
  let out : Array[String] = []
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '"' {
      let buf = StringBuilder()
      i = i + 1
      while i < chars.length() && chars[i] != '"' {
        buf.write_char(chars[i])
        i = i + 1
      }
      out.push(buf.to_string())
    }
    i = i + 1
  }
  out
}

///|
fn split_lines(text : String) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let mut buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\n' {
      out.push(buf.to_string())
      buf = StringBuilder()
    } else if chars[i] != '\r' {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  out.push(buf.to_string())
  out
}

///|
fn split_eq(line : String) -> Array[String] {
  let chars = line.to_array()
  let mut i = 0
  while i < chars.length() && chars[i] != '=' {
    i = i + 1
  }
  if i >= chars.length() {
    [line]
  } else {
    [slice_between(line, 0, i), slice_between(line, i + 1, chars.length())]
  }
}

///|
fn slice_between(text : String, start : Int, end : Int) -> String {
  let chars = text.to_array()
  let buf = StringBuilder()
  let mut i = start
  while i < end && i < chars.length() {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn trim(text : String) -> String {
  let chars = text.to_array()
  let mut a = 0
  let mut b = chars.length()
  while a < b {
    let c = chars[a]
    if c == ' ' || c == '\t' {
      a = a + 1
    } else {
      break
    }
  }
  while b > a {
    let c = chars[b - 1]
    if c == ' ' || c == '\t' {
      b = b - 1
    } else {
      break
    }
  }
  slice_between(text, a, b)
}

///|
fn unquote(text : String) -> String {
  let chars = text.to_array()
  if chars.length() >= 2 && chars[0] == '"' && chars[chars.length() - 1] == '"' {
    slice_between(text, 1, chars.length() - 1)
  } else {
    text
  }
}

///|
fn starts_with(text : String, prefix : String) -> Bool {
  let a = text.to_array()
  let b = prefix.to_array()
  if a.length() < b.length() {
    return false
  }
  let mut i = 0
  while i < b.length() {
    if a[i] != b[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn ends_with(text : String, suffix : String) -> Bool {
  let a = text.to_array()
  let b = suffix.to_array()
  if a.length() < b.length() {
    return false
  }
  let mut i = 0
  while i < b.length() {
    if a[a.length() - b.length() + i] != b[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn dots_to_slashes(pkg : String) -> String {
  let chars = pkg.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '.' {
      buf.write_char('/')
    } else {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn slashes_to_dots(pkg : String) -> String {
  let chars = pkg.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' {
      buf.write_char('.')
    } else {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn default_package(pkg : String) -> String {
  let chars = pkg.to_array()
  let buf = StringBuilder()
  let mut cap = true
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '/' || c == '.' {
      cap = true
    } else if cap {
      if c >= 'a' && c <= 'z' {
        match (c.to_int() - 32).to_char() {
          Some(up) => buf.write_char(up)
          None => buf.write_char(c)
        }
      } else {
        buf.write_char(c)
      }
      cap = false
    } else {
      buf.write_char(c)
    }
    i = i + 1
  }
  buf.to_string()
}

///|
/// `android/widget/LinearLayout$LayoutParams` → `LinearLayout_LayoutParams`.
pub fn moon_simple_name(binary : String) -> String {
  let chars = binary.to_array()
  let mut start = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' {
      start = i + 1
    }
    i = i + 1
  }
  let buf = StringBuilder()
  let mut first = true
  while start < chars.length() {
    let c = chars[start]
    if c == '$' {
      buf.write_char('_')
      first = false
    } else if first && c >= 'a' && c <= 'z' {
      match (c.to_int() - 32).to_char() {
        Some(up) => buf.write_char(up)
        None => buf.write_char(c)
      }
      first = false
    } else {
      buf.write_char(c)
      first = false
    }
    start = start + 1
  }
  buf.to_string()
}

///|
pub fn binary_package(binary : String) -> String {
  let chars = binary.to_array()
  let mut last = -1
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' {
      last = i
    }
    i = i + 1
  }
  if last <= 0 {
    ""
  } else {
    let buf = StringBuilder()
    i = 0
    while i < last {
      buf.write_char(chars[i])
      i = i + 1
    }
    buf.to_string()
  }
}