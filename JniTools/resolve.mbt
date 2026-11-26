///|
/// One meth after hierarchy merge, nullability, `since`, and overload naming.
pub struct RichMethod {
  mut owner : String
  mut declared : String
  name : String
  descriptor : String
  access : Int32
  is_ctor : Bool
  is_static : Bool
  checked_throws : Array[String]
  signature : String
  param_null : Array[NullKind]
  ret_null : NullKind
  since : Int32
  removed : Int32
  mut moon_name : String
  mut pinned : Bool
  /// From the class file's `LocalVariableTable` (`""` where unknown).
  param_names : Array[String]
}

///|
pub struct RichField {
  name : String
  descriptor : String
  access : Int32
  is_static : Bool
  is_final : Bool
  constant : FieldValue?
  signature : String
  null_kind : NullKind
  since : Int32
  removed : Int32
}

///|
pub struct ClassIr {
  binary : String
  access : Int32
  super_name : String
  interfaces : Array[String]
  signature : String
  moon_name : String
  methods : Array[RichMethod]
  fields : Array[RichField]
  since : Int32
  removed : Int32
  ancestors : Array[String]
}

///|
/// Lazy class-file cache over one or more jars. Names are binary
/// (`android/widget/TextView`). `jar`/`slots` is the first jar; `extra`
/// holds later ones in lookup order (the first jar naming a class wins).
/// Classes of `listed` extras count as this index's own
/// (`binaries_unsorted`); the others are fallbacks (`android.jar`).
pub struct ClassIndex {
  jar : Jar
  slots : @hashmap.HashMap[String, Int32]
  cache : @hashmap.HashMap[String, ClassFile]
  extra : Array[ExtraJar]
}

///|
struct ExtraJar {
  jar : Jar
  slots : @hashmap.HashMap[String, Int32]
  listed : Bool
}

///|
pub fn ClassIndex::open(path : String) -> ClassIndex? {
  match Jar::open_path(path) {
    None => None
    Some(jar) => Some(index_of(jar))
  }
}

///|
pub fn ClassIndex::from_jar(jar : Jar) -> ClassIndex {
  index_of(jar)
}

///|
fn index_of(jar : Jar) -> ClassIndex {
  {
    jar,
    slots: slots_of(jar),
    cache: @hashmap.HashMap::HashMap([]),
    extra: [],
  }
}

///|
fn slots_of(jar : Jar) -> @hashmap.HashMap[String, Int32] {
  let slots = @hashmap.HashMap::HashMap([])
  let mut i = 0
  let n = jar.count()
  while i < n {
    let name = jar.name_at(i)
    if ends_with(name, ".class") {
      let binary = strip_suffix(name, ".class")
      slots.set(binary, i)
    }
    i = i + 1
  }
  slots
}

///|
/// `self` first, then `extra` (and its own extras) as fallbacks whose
/// classes are not listed as this index's own.
pub fn ClassIndex::with_fallback(
  self : ClassIndex,
  extra : ClassIndex,
) -> ClassIndex {
  self.chain(extra, false)
}

///|
/// `self` first, then `more`, whose classes are listed as this index's own
/// (several androidx jars generated as one set).
pub fn ClassIndex::with_listed(
  self : ClassIndex,
  more : ClassIndex,
) -> ClassIndex {
  self.chain(more, true)
}

///|
fn ClassIndex::chain(
  self : ClassIndex,
  other : ClassIndex,
  listed : Bool,
) -> ClassIndex {
  let extra = self.extra.copy()
  extra.push({ jar: other.jar, slots: other.slots, listed, })
  for e in other.extra {
    extra.push({ jar: e.jar, slots: e.slots, listed: listed && e.listed, })
  }
  { jar: self.jar, slots: self.slots, cache: self.cache, extra, }
}

///|
pub fn ClassIndex::binaries(self : ClassIndex) -> Array[String] {
  let out = self.binaries_unsorted()
  sort_strings(out)
  out
}

///|
pub fn ClassIndex::binaries_unsorted(self : ClassIndex) -> Array[String] {
  let out : Array[String] = []
  let seen : @hashmap.HashMap[String, Bool] = @hashmap.HashMap::HashMap([])
  self.slots.each(fn(name, _) {
    out.push(name)
    seen.set(name, true)
  })
  for e in self.extra {
    if e.listed {
      e.slots.each(fn(name, _) {
        if seen.get(name) is None {
          out.push(name)
          seen.set(name, true)
        }
      })
    }
  }
  out
}

///|
pub fn ClassIndex::load(self : ClassIndex, binary : String) -> ClassFile? {
  match self.cache.get(binary) {
    Some(file) => Some(file)
    None =>
      match self.slot_bytes(binary) {
        None => None
        Some(bytes) =>
          match ClassFile::parse(bytes) {
            Err(_) => None
            Ok(file) => {
              self.cache.set(binary, file)
              Some(file)
            }
          }
      }
  }
}

///|
fn ClassIndex::slot_bytes(self : ClassIndex, binary : String) -> Bytes? {
  match self.slots.get(binary) {
    Some(slot) => Some(self.jar.bytes_at(slot))
    None => {
      for e in self.extra {
        match e.slots.get(binary) {
          Some(slot) => return Some(e.jar.bytes_at(slot))
          None => ()
        }
      }
      None
    }
  }
}

///|
pub fn ClassIndex::parse_all(self : ClassIndex) -> (Int32, Int32) {
  let mut i = 0
  let n = self.jar.count()
  let mut ok = 0
  let mut bad = 0
  while i < n {
    let name = self.jar.name_at(i)
    if ends_with(name, ".class") {
      let bytes = self.jar.bytes_at(i)
      match ClassFile::parse(bytes) {
        Ok(_) => ok = ok + 1
        Err(_) => bad = bad + 1
      }
    }
    i = i + 1
  }
  (ok, bad)
}

///|
fn strip_suffix(text : String, suffix : String) -> String {
  match text.strip_suffix(suffix) {
    Some(rest) => rest.to_owned()
    None => text
  }
}

///|
fn collect_ancestors(index : ClassIndex, binary : String) -> Array[String] {
  let out : Array[String] = []
  let seen = @hashmap.HashMap::HashMap([])
  let work : Array[String] = []
  match index.load(binary) {
    None => ()
    Some(file) => {
      if file.super_class != "" {
        work.push(file.super_class)
      }
      let mut i = 0
      while i < file.interfaces.length() {
        work.push(file.interfaces[i])
        i = i + 1
      }
    }
  }
  let mut n = 0
  while n < work.length() {
    let name = work[n]
    n = n + 1
    if name == "" || seen.contains(name) {
      continue
    }
    seen.set(name, 1)
    match index.load(name) {
      None => ()
      Some(file) => {
        if name != binary {
          out.push(name)
        }
        if file.super_class != "" {
          work.push(file.super_class)
        }
        let mut i = 0
        while i < file.interfaces.length() {
          work.push(file.interfaces[i])
          i = i + 1
        }
      }
    }
  }
  sort_strings(out)
  out
}

///|
let resolve_stamp : @ref.Ref[String] = @ref.Ref("")

///|
let resolve_memo : @ref.Ref[@hashmap.HashMap[String, ClassIr]] = @ref.Ref(
  @hashmap.HashMap::HashMap([]),
)

///|
let moon_name_memo : @ref.Ref[@hashmap.HashMap[String, String]] = @ref.Ref(
  @hashmap.HashMap::HashMap([]),
)

///|
pub fn set_resolve_stamp(stamp : String) -> Unit {
  if resolve_stamp.val != stamp {
    resolve_stamp.val = stamp
    resolve_memo.val = @hashmap.HashMap::HashMap([])
    moon_name_memo.val = @hashmap.HashMap::HashMap([])
  }
}

///|
pub fn cached_moon_name(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  declared : String,
  name : String,
  descriptor : String,
) -> String {
  let key = declared + "\n" + name + "\n" + descriptor
  match moon_name_memo.val.get(key) {
    Some(found) => found
    None => {
      fill_moon_names(index, api, config, declared)
      match moon_name_memo.val.get(key) {
        Some(found) => found
        None => ""
      }
    }
  }
}

///|
fn fill_moon_names(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  declared : String,
) -> Unit {
  match resolve_class(index, api, declared, config) {
    None => ()
    Some(parent) => {
      let mut i = 0
      while i < parent.methods.length() {
        let item = parent.methods[i]
        if item.declared == declared {
          let key = declared + "\n" + item.name + "\n" + item.descriptor
          moon_name_memo.val.set(key, item.moon_name)
        }
        i = i + 1
      }
    }
  }
}

///|
pub fn resolve_class(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
) -> ClassIr? {
  if resolve_stamp.val != "" {
    let key = resolve_stamp.val + "\n" + binary
    match resolve_memo.val.get(key) {
      Some(hit) => return Some(hit)
      None =>
        match resolve_class_uncached(index, api, binary, config) {
          None => None
          Some(ir) => {
            resolve_memo.val.set(key, ir)
            Some(ir)
          }
        }
    }
  } else {
    resolve_class_uncached(index, api, binary, config)
  }
}

///|
fn resolve_class_uncached(
  index : ClassIndex,
  api : ApiDb,
  binary : String,
  config : TransConfig,
) -> ClassIr? {
  if config.skips(binary) {
    return None
  }
  match index.load(binary) {
    None => None
    Some(file) => {
      let merged = merged_methods(index, api, file)
      retarget_owner(merged, file.this_class)
      adopt_hidden(index, merged, file.this_class)
      let methods = name_overloads(merged, config)
      let fields = own_fields(index, api, file)
      let fact = match api.class_fact(binary) {
        None => { since: 0, removed: 0, }
        Some(have) => have
      }
      Some({
        binary,
        access: file.access,
        super_name: file.super_class,
        interfaces: file.interfaces,
        signature: file.signature,
        moon_name: config.type_name(binary),
        methods,
        fields,
        since: fact.since,
        removed: fact.removed,
        ancestors: collect_ancestors(index, binary).filter(a => {
          is_public_class(index, a)
        }),
      })
    }
  }
}

///|
/// A descriptor naming a non-public class (package-private helpers in
/// androidx, e.g. `NestedAdapterWrapper`): no wrapper exists for it and
/// callers cannot obtain one, so the member is left out.
fn mentions_hidden(index : ClassIndex, desc : String) -> Bool {
  let mut start = -1
  let n = desc.length()
  for i in 0..<n {
    let cu = desc.code_unit_at(i).to_int()
    if start < 0 && cu == 'L'.to_int() {
      start = i + 1
    } else if start >= 0 && cu == ';'.to_int() {
      if !is_public_class(index, slice_between(desc, start, i)) {
        return true
      }
      start = -1
    }
  }
  false
}

///|
/// Members inherited from a non-public class (`TypefaceCompatBaseImpl`,
/// package-private in androidx) have no wrapper to forward to: they become
/// the emitting class's own members (JNI resolves them through it).
fn adopt_hidden(
  index : ClassIndex,
  methods : Array[RichMethod],
  binary : String,
) -> Unit {
  for meth in methods {
    if meth.declared != binary && !is_public_class(index, meth.declared) {
      meth.declared = binary
    }
  }
}

///|
fn is_public_class(index : ClassIndex, binary : String) -> Bool {
  match index.load(binary) {
    Some(file) => (file.access & 0x0001) != 0
    None => true
  }
}

///|
fn retarget_owner(methods : Array[RichMethod], binary : String) -> Unit {
  let mut i = 0
  while i < methods.length() {
    if !methods[i].is_static && !methods[i].is_ctor {
      methods[i].owner = binary
    }
    i = i + 1
  }
}

///|
fn own_fields(
  index : ClassIndex,
  api : ApiDb,
  file : ClassFile,
) -> Array[RichField] {
  let out : Array[RichField] = []
  let mut i = 0
  while i < file.fields.length() {
    let field = file.fields[i]
    if field_visible(field.access) &&
      !field.name.contains("$") &&
      !mentions_hidden(index, field.descriptor) {
      let fact = match api.field_fact(file.this_class, field.name) {
        Some(have) => have
        None =>
          match api.class_fact(file.this_class) {
            Some(have) => { since: have.since, removed: 0, }
            None => { since: 0, removed: 0, }
          }
      }
      out.push({
        name: field.name,
        descriptor: field.descriptor,
        access: field.access,
        is_static: field.is_static,
        is_final: field.is_final,
        constant: field.constant,
        signature: field.signature,
        null_kind: if never_null_field(file.this_class, field) {
          NonNull
        } else {
          field.null_kind
        },
        since: fact.since,
        removed: fact.removed,
      })
    }
    i = i + 1
  }
  out
}

///|
/// Enum constants and Kotlin's `Companion` / `INSTANCE` singletons are
/// initialized by `<clinit>` and never null.
fn never_null_field(owner : String, field : ClassField) -> Bool {
  if !field.is_static || !field.is_final {
    return false
  }
  if (field.access & 0x4000) != 0 {
    return true
  }
  (field.name == "Companion" && field.descriptor == "L" + owner + "$Companion;") ||
  (field.name == "INSTANCE" && field.descriptor == "L" + owner + ";")
}

///|
fn field_visible(access : Int32) -> Bool {
  let is_public = (access & 0x0001) != 0
  let is_protected = (access & 0x0004) != 0
  let synthetic = (access & 0x1000) != 0
  (is_public || is_protected) && !synthetic
}

///|
fn method_visible(access : Int32) -> Bool {
  let is_public = (access & 0x0001) != 0
  let is_protected = (access & 0x0004) != 0
  let bridge = (access & 0x0040) != 0
  let synthetic = (access & 0x1000) != 0
  (is_public || is_protected) && !bridge && !synthetic
}

///|
/// Kotlin-compiled members with no sound Java-level wrapper: names with
/// `$` (`internal` members mangled as `foo$module_release`, `access$…`,
/// `…$default` default-argument stubs) and `suspend` functions, whose
/// trailing `Continuation` parameter cannot be supplied from MoonBit.
fn kotlin_hidden(meth : ClassMethod) -> Bool {
  meth.name.contains("$") ||
  meth.descriptor.contains("Lkotlin/coroutines/Continuation;)")
}

///|
fn merged_methods(
  index : ClassIndex,
  api : ApiDb,
  file : ClassFile,
) -> Array[RichMethod] {
  let out : Array[RichMethod] = []
  let seen = @hashmap.HashMap::HashMap([])
  add_declared(index, api, file, true, out, seen)
  let mut cur = file.super_class
  let mut steps = 0
  while cur != "" && cur != "java/lang/Object" && steps < 64 {
    match index.load(cur) {
      None => cur = ""
      Some(parent) => {
        add_declared(index, api, parent, false, out, seen)
        walk_interfaces(index, api, parent.interfaces, out, seen)
        cur = parent.super_class
        steps = steps + 1
      }
    }
  }
  walk_interfaces(index, api, file.interfaces, out, seen)
  out
}

///|
fn walk_interfaces(
  index : ClassIndex,
  api : ApiDb,
  names : Array[String],
  out : Array[RichMethod],
  seen : @hashmap.HashMap[String, Int32],
) -> Unit {
  let mut i = 0
  while i < names.length() {
    match index.load(names[i]) {
      None => ()
      Some(file) => {
        add_declared(index, api, file, false, out, seen)
        walk_interfaces(index, api, file.interfaces, out, seen)
      }
    }
    i = i + 1
  }
}

///|
fn add_declared(
  index : ClassIndex,
  api : ApiDb,
  file : ClassFile,
  own : Bool,
  out : Array[RichMethod],
  seen : @hashmap.HashMap[String, Int32],
) -> Unit {
  let mut i = 0
  while i < file.methods.length() {
    let meth = file.methods[i]
    let ctor = meth.name == "<init>"
    let skip_static = !own && (meth.is_static || ctor)
    let clinit = meth.name == "<clinit>"
    if !clinit && !skip_static {
      let key = meth.name + " " + meth.descriptor
      if (meth.access & 0x0040) != 0 {
        seen.set(key, 1)
      } else if method_visible(meth.access) &&
        !kotlin_hidden(meth) &&
        !seen.contains(key) &&
        !mentions_hidden(index, meth.descriptor) {
        seen.set(key, 1)
        out.push(to_rich(index, api, file.this_class, meth))
      }
    }
    i = i + 1
  }
}

///|
fn to_rich(
  index : ClassIndex,
  api : ApiDb,
  declared : String,
  meth : ClassMethod,
) -> RichMethod {
  let pairs : Array[(String, Array[String])] = []
  let mut i = 0
  while i < meth.throws.length() {
    pairs.push((meth.throws[i], exception_parents(index, meth.throws[i])))
    i = i + 1
  }
  let fact = match api.method_fact(declared, meth.name, meth.descriptor) {
    Some(have) => have
    None => {
      let class_since = match api.class_fact(declared) {
        Some(have) => have.since
        None => 0
      }
      match api.inherited_method_fact(declared, meth.name, meth.descriptor) {
        Some(up) if up.since > class_since => { since: up.since, removed: 0, }
        _ => { since: class_since, removed: 0, }
      }
    }
  }
  {
    owner: declared,
    declared,
    name: meth.name,
    descriptor: meth.descriptor,
    access: meth.access,
    is_ctor: meth.name == "<init>",
    is_static: meth.is_static,
    checked_throws: checked_throws(pairs),
    signature: meth.signature,
    param_null: meth.param_null,
    ret_null: meth.ret_null,
    since: fact.since,
    removed: fact.removed,
    moon_name: "",
    pinned: false,
    param_names: meth.param_names,
  }
}

///|
fn exception_parents(index : ClassIndex, name : String) -> Array[String] {
  let out : Array[String] = []
  let mut cur = name
  let mut steps = 0
  while cur != "" && steps < 64 {
    out.push(cur)
    steps = steps + 1
    match index.load(cur) {
      None => cur = ""
      Some(file) => cur = file.super_class
    }
  }
  out
}
