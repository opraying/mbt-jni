///|
/// JVM generic `Signature` attributes (JVMS 4.7.9.1) mapped onto MoonBit
/// type parameters. See TRANSLATOR.md, "Generics".
priv enum GType {
  GPrim
  GClass(String, Array[GArg])
  GVar(String)
  GArr(GType)
  GErased
}

///|
priv enum GArg {
  GExact(GType)
  GUpper(GType)
  GLower(GType)
  GStar
}

///|
priv struct ClassGen {
  tparams : Array[String]
  supers : Array[GType]
}

///|
priv struct MethodGen {
  tparams : Array[String]
  args : Array[GType]
  ret : GType
}

///|
priv struct SigReader {
  chars : Array[Char]
  mut pos : Int32
  mut bad : Bool
}

///|
fn SigReader::new(text : String) -> SigReader {
  { chars: text.to_array(), pos: 0, bad: false, }
}

///|
fn SigReader::peek(self : SigReader) -> Char {
  if self.pos < self.chars.length() {
    self.chars[self.pos]
  } else {
    '\u0000'
  }
}

///|
fn SigReader::next(self : SigReader) -> Char {
  let c = self.peek()
  if self.pos < self.chars.length() {
    self.pos = self.pos + 1
  } else {
    self.bad = true
  }
  c
}

///|
fn SigReader::ident(self : SigReader, stops : String) -> String {
  let buf = StringBuilder()
  while self.pos < self.chars.length() && !stops.contains_char(self.peek()) {
    buf.write_char(self.next())
  }
  buf.to_string()
}

///|
fn SigReader::type_params(self : SigReader) -> Array[String] {
  let out : Array[String] = []
  if self.peek() != '<' {
    return out
  }
  ignore(self.next())
  while !self.bad && self.peek() != '>' {
    let name = self.ident(":>")
    if name == "" || self.peek() != ':' {
      self.bad = true
      return out
    }
    out.push(name)
    while !self.bad && self.peek() == ':' {
      ignore(self.next())
      let c = self.peek()
      if c == 'L' || c == 'T' || c == '[' {
        ignore(self.ref_type())
      }
    }
  }
  ignore(self.next())
  out
}

///|
fn SigReader::ref_type(self : SigReader) -> GType {
  match self.next() {
    'L' => self.class_type()
    'T' => {
      let name = self.ident(";")
      ignore(self.next())
      GVar(name)
    }
    '[' => GArr(self.any_type())
    _ => {
      self.bad = true
      GErased
    }
  }
}

///|
fn SigReader::any_type(self : SigReader) -> GType {
  match self.peek() {
    'Z' => {
      ignore(self.next())
      GPrim
    }
    'B' => {
      ignore(self.next())
      GPrim
    }
    'C' => {
      ignore(self.next())
      GPrim
    }
    'S' => {
      ignore(self.next())
      GPrim
    }
    'I' => {
      ignore(self.next())
      GPrim
    }
    'J' => {
      ignore(self.next())
      GPrim
    }
    'F' => {
      ignore(self.next())
      GPrim
    }
    'D' => {
      ignore(self.next())
      GPrim
    }
    'V' => {
      ignore(self.next())
      GPrim
    }
    _ => self.ref_type()
  }
}

///|
/// `Outer<T>.Inner<U>` keeps `Outer$Inner` and only the innermost arguments.
fn SigReader::class_type(self : SigReader) -> GType {
  let mut name = self.ident("<.;")
  let mut args : Array[GArg] = []
  while !self.bad {
    match self.peek() {
      '<' => args = self.type_args()
      '.' => {
        ignore(self.next())
        name = name + "$" + self.ident("<.;")
        args = []
      }
      ';' => {
        ignore(self.next())
        break
      }
      _ => self.bad = true
    }
  }
  GClass(name, args)
}

///|
fn SigReader::type_args(self : SigReader) -> Array[GArg] {
  let out : Array[GArg] = []
  ignore(self.next())
  while !self.bad && self.peek() != '>' {
    match self.peek() {
      '*' => {
        ignore(self.next())
        out.push(GStar)
      }
      '+' => {
        ignore(self.next())
        out.push(GUpper(self.ref_type()))
      }
      '-' => {
        ignore(self.next())
        out.push(GLower(self.ref_type()))
      }
      _ => out.push(GExact(self.ref_type()))
    }
  }
  ignore(self.next())
  out
}

///|
fn parse_class_sig(text : String) -> ClassGen? {
  if text == "" {
    return None
  }
  let r = SigReader::new(text)
  let tparams = r.type_params()
  let supers : Array[GType] = []
  while !r.bad && r.pos < r.chars.length() {
    supers.push(r.ref_type())
  }
  if r.bad {
    None
  } else {
    Some({ tparams, supers, })
  }
}

///|
fn parse_method_sig(text : String) -> MethodGen? {
  if text == "" {
    return None
  }
  let r = SigReader::new(text)
  let tparams = r.type_params()
  if r.next() != '(' {
    return None
  }
  let args : Array[GType] = []
  while !r.bad && r.peek() != ')' {
    args.push(r.any_type())
  }
  ignore(r.next())
  let ret = r.any_type()
  if r.bad {
    None
  } else {
    Some({ tparams, args, ret, })
  }
}

///|
/// MoonBit type-variable name for a Java one: short upper-case names stay
/// (`E`, `K`, `V`, `T`), anything else gets a `T` prefix so it cannot
/// shadow a MoonBit or generated type name.
fn moon_tvar(java : String) -> String {
  let chars = java.to_array()
  let short = chars.length() <= 2 &&
    chars.length() > 0 &&
    chars[0] >= 'A' &&
    chars[0] <= 'Z' &&
    chars.all(c => (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'))
  if short {
    return java
  }
  let buf = StringBuilder()
  if chars.contains('_') {
    // `T_CONS` -> `TCons`, `T_SPLITR` -> `TSplitr`.
    let mut start_piece = true
    for c in chars {
      if c == '_' {
        start_piece = true
      } else if (c >= 'A' && c <= 'Z') ||
        (c >= 'a' && c <= 'z') ||
        (c >= '0' && c <= '9') {
        buf.write_char(
          if start_piece {
            c.to_ascii_uppercase()
          } else {
            c.to_ascii_lowercase()
          },
        )
        start_piece = false
      }
    }
    let text = buf.to_string()
    return if text.has_prefix("T") { text } else { "T" + text }
  }
  buf.write_char('T')
  for c in chars {
    if (c >= 'A' && c <= 'Z') ||
      (c >= 'a' && c <= 'z') ||
      (c >= '0' && c <= '9') {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// The class index used for generic lookups of referenced classes. Set by
/// every emit entry point before it renders types.
let gen_index : @ref.Ref[ClassIndex?] = @ref.Ref(None)

///|
let class_gen_memo : Map[String, ClassGen] = Map([])

///|
fn set_gen_index(index : ClassIndex) -> Unit {
  gen_index.val = Some(index)
}

///|
fn class_gen(binary : String) -> ClassGen {
  match class_gen_memo.get(binary) {
    Some(hit) => hit
    None => {
      let found = match gen_index.val {
        None => None
        Some(index) =>
          match index.load(binary) {
            None => None
            Some(file) => parse_class_sig(file.signature)
          }
      }
      let value : ClassGen = match found {
        Some(gen) => gen
        None => { tparams: [], supers: [], }
      }
      class_gen_memo.set(binary, value)
      value
    }
  }
}

///|
/// MoonBit names of the class's own type parameters, in Java order.
fn class_vars(binary : String) -> Array[String] {
  class_gen(binary).tparams.map(moon_tvar)
}

///|
/// `List[@JniRuntime.JObject]`-style erased arguments for a generic class.
fn erased_args(binary : String) -> String {
  let n = class_gen(binary).tparams.length()
  if n == 0 {
    return ""
  }
  let parts : Array[String] = []
  for _ in 0..<n {
    parts.push("@JniRuntime.JObject")
  }
  "[" + parts.join(", ") + "]"
}

///|
/// Type position for a class reference without generic information.
fn qual_full(binary : String, config : TransConfig, pkg : String) -> String {
  let q = qual_type(binary, config, pkg)
  if q == "@JniRuntime.JObject" {
    q
  } else {
    q + erased_args(binary)
  }
}

///|
/// What a Java type variable stands for while rendering one member.
/// `moon_var` is set when it is a MoonBit type variable (needs a
/// `JavaObject` bound at top-level positions).
priv struct Bound {
  ty : String
  path : String
  moon_var : String?
  binary : String
}

///|
fn bound_erased() -> Bound {
  {
    ty: "@JniRuntime.JObject",
    path: "@JniRuntime.JObject",
    moon_var: None,
    binary: "",
  }
}

///|
fn bound_var(name : String) -> Bound {
  { ty: name, path: name, moon_var: Some(name), binary: "", }
}

///|
/// Type-argument position: anything without a sound MoonBit spelling
/// (wildcard `?`/`? super`, primitive arrays, unknown variables) erases to
/// `@JniRuntime.JObject`; `? extends X` uses `X`.
fn render_arg(
  t : GType,
  env : Map[String, Bound],
  config : TransConfig,
  pkg : String,
) -> String {
  match t {
    GVar(v) =>
      match env.get(v) {
        Some(b) => b.ty
        None => "@JniRuntime.JObject"
      }
    GClass(name, args) => {
      let q = qual_type(name, config, pkg)
      if q == "@JniRuntime.JObject" {
        return q
      }
      let n = class_gen(name).tparams.length()
      if n == 0 {
        q
      } else if args.length() != n {
        q + erased_args(name)
      } else {
        let parts = args.map(a => {
          match a {
            GExact(x) | GUpper(x) => render_arg(x, env, config, pkg)
            GLower(_) | GStar => "@JniRuntime.JObject"
          }
        })
        q + "[" + parts.join(", ") + "]"
      }
    }
    GPrim | GArr(_) | GErased => "@JniRuntime.JObject"
  }
}

///|
fn gtype_mentions(t : GType, names : Array[String]) -> Bool {
  match t {
    GVar(v) => names.contains(v)
    GClass(_, args) =>
      args
      .iter()
      .any(a => {
        match a {
          GExact(x) | GUpper(x) | GLower(x) => gtype_mentions(x, names)
          GStar => false
        }
      })
    GArr(x) => gtype_mentions(x, names)
    _ => false
  }
}

///|
fn gtype_binaries(t : GType, out : Array[String]) -> Unit {
  match t {
    GClass(name, args) => {
      out.push(name)
      for a in args {
        match a {
          GExact(x) | GUpper(x) | GLower(x) => gtype_binaries(x, out)
          GStar => ()
        }
      }
    }
    GArr(x) => gtype_binaries(x, out)
    _ => ()
  }
}

///|
/// Substitution of a supertype's variables, as GTypes over the variables of
/// the class being emitted. A missing entry means "erased".
fn apply_subst(t : GType, sigma : Map[String, GType]) -> GType {
  match t {
    GVar(v) =>
      match sigma.get(v) {
        Some(x) => x
        None => GErased
      }
    GClass(name, args) =>
      GClass(
        name,
        args.map(a => {
          match a {
            GExact(x) => GExact(apply_subst(x, sigma))
            GUpper(x) => GUpper(apply_subst(x, sigma))
            GLower(x) => GLower(apply_subst(x, sigma))
            GStar => GStar
          }
        }),
      )
    GArr(x) => GArr(apply_subst(x, sigma))
    other => other
  }
}

///|
/// For each generic ancestor of `binary`: its Java variable -> GType over
/// `binary`'s own variables (`GVar` with the Java name). Raw supertypes and
/// wildcard arguments leave the variable out (erased).
fn ancestor_substs(binary : String) -> Map[String, Map[String, GType]] {
  let out : Map[String, Map[String, GType]] = Map([])
  let own : Map[String, GType] = Map([])
  for v in class_gen(binary).tparams {
    own.set(v, GVar(v))
  }
  out.set(binary, own)
  let work : Array[String] = [binary]
  let mut n = 0
  while n < work.length() {
    let cur = work[n]
    n = n + 1
    let sigma = match out.get(cur) {
      Some(s) => s
      None => Map([])
    }
    for sup in class_gen(cur).supers {
      match sup {
        GClass(name, args) =>
          if !out.contains(name) {
            let params = class_gen(name).tparams
            let mapped : Map[String, GType] = Map([])
            if args.length() == params.length() {
              for i in 0..<params.length() {
                match args[i] {
                  GExact(x) => mapped.set(params[i], apply_subst(x, sigma))
                  _ => ()
                }
              }
            }
            out.set(name, mapped)
            work.push(name)
          }
        _ => ()
      }
    }
  }
  out
}

///|
/// Render a substituted GType (over the emitted class's variables) as the
/// `Bound` of a supertype variable.
fn bound_of(
  t : GType,
  own : Map[String, Bound],
  config : TransConfig,
  pkg : String,
) -> Bound {
  match t {
    GVar(v) =>
      match own.get(v) {
        Some(b) => b
        None => bound_erased()
      }
    GClass(name, _) => {
      let q = qual_type(name, config, pkg)
      if q == "@JniRuntime.JObject" {
        bound_erased()
      } else {
        {
          ty: render_arg(t, own, config, pkg),
          path: q,
          moon_var: None,
          binary: name,
        }
      }
    }
    _ => bound_erased()
  }
}

///|
/// Own-variable environment of a class: `E -> E`.
fn own_env(binary : String) -> Map[String, Bound] {
  let env : Map[String, Bound] = Map([])
  for v in class_gen(binary).tparams {
    env.set(v, bound_var(moon_tvar(v)))
  }
  env
}

///|
/// Environment for members declared on `declared` seen from `binary`.
fn inherited_env(
  binary : String,
  declared : String,
  config : TransConfig,
  pkg : String,
) -> Map[String, Bound] {
  let own = own_env(binary)
  if declared == binary {
    return own
  }
  let env : Map[String, Bound] = Map([])
  let substs = ancestor_substs(binary)
  let sigma = match substs.get(declared) {
    Some(s) => s
    None => Map([])
  }
  for v in class_gen(declared).tparams {
    match sigma.get(v) {
      Some(t) => env.set(v, bound_of(t, own, config, pkg))
      None => env.set(v, bound_erased())
    }
  }
  env
}

///|
/// One member's typing. `None` slots keep the descriptor-based rendering.
priv struct Typing {
  ret : Bound?
  ret_ty : String?
  args : Array[String?]
  /// A parameter rendered as if its descriptor named this class instead
  /// (`AdapterView<SpinnerAdapter>.setAdapter` takes `[T : IsSpinnerAdapter]`).
  views : Array[String?]
  vars : Array[String]
  taken : Array[String]
}

///|
fn no_typing(n : Int32) -> Typing {
  {
    ret: None,
    ret_ty: None,
    args: Array::make(n, None),
    views: Array::make(n, None),
    vars: [],
    taken: [],
  }
}

///|
/// Typing of `meth` on the emitted class.
/// `env` maps the declaring class's Java variables; `class_moon` are the
/// emitted class's own MoonBit variables (declared on every instance member
/// and constructor).
fn method_typing(
  meth : RichMethod,
  n_args : Int32,
  env0 : Map[String, Bound],
  class_moon : Array[String],
  config : TransConfig,
  pkg : String,
) -> Typing {
  let with_class = !meth.is_static
  let class_list = if with_class { class_moon } else { [] }
  let gen = match parse_method_sig(meth.signature) {
    Some(g) => g
    None => {
      let t = no_typing(n_args)
      return { ..t, vars: class_list.copy(), taken: class_list.copy(), }
    }
  }
  let env : Map[String, Bound] = Map([])
  if with_class {
    env0.each((k, b) => env.set(k, b))
  }
  let taken : Array[String] = class_list.copy()
  let method_moon : Array[String] = []
  for v in gen.tparams {
    let mut name = moon_tvar(v)
    while taken.contains(name) {
      name = name + "1"
    }
    taken.push(name)
    method_moon.push(name)
    env.set(v, bound_var(name))
  }
  let needs_bound : Array[String] = []
  let note = fn(b : Bound) {
    match b.moon_var {
      Some(name) => if !needs_bound.contains(name) { needs_bound.push(name) }
      None => ()
    }
  }
  // Parameters: a type variable is typed (`e : E`); a generic class whose
  // exact arguments name a method variable that the return also names is
  // typed (`Class[T]`), so the variable is inferred from the argument.
  let args : Array[String?] = Array::make(n_args, None)
  let views : Array[String?] = Array::make(n_args, None)
  if gen.args.length() == n_args {
    let ret_vars = gen.tparams.filter(v => gtype_mentions(gen.ret, [v]))
    for i in 0..<n_args {
      match gen.args[i] {
        GVar(v) =>
          match env.get(v) {
            Some(b) =>
              if b.moon_var is Some(_) {
                note(b)
                args[i] = Some(b.ty)
              } else if b.path == "@JniRuntime.JObject" {
                // Erased (raw or wildcard supertype): `JObject`, matching
                // the typed parent a forward calls.
                args[i] = Some(b.ty)
              } else if b.ty == b.path &&
                b.binary != "java/lang/String" &&
                b.binary != "java/lang/CharSequence" &&
                qual_trait(b.binary, config, pkg) != "" {
                // A concrete class keeps a witness so subclasses are accepted.
                views[i] = Some(b.binary)
              } else {
                args[i] = Some(b.ty)
              }
            None => ()
          }
        GClass(name, cargs) as t =>
          if ret_vars.length() > 0 &&
            name != "java/lang/String" &&
            class_gen(name).tparams.length() == cargs.length() &&
            cargs.length() > 0 &&
            cargs.iter().all(a => a is GExact(_)) &&
            gtype_mentions(t, ret_vars) &&
            qual_type(name, config, pkg) != "@JniRuntime.JObject" {
            args[i] = Some(render_arg(t, env, config, pkg))
          }
        _ => ()
      }
    }
  }
  // A method variable that only the return names is unconstrained once the
  // parameters are erased (`<U> Optional<U> flatMap(Function<..>)`): the
  // caller could pick any `U` and get a wrongly typed wrapper, so it
  // degrades to its erasure. Static factories without reference parameters
  // (`Optional.empty()`, `HashMap.newHashMap(int)`) stay generic.
  let only_prims = gen.args.iter().all(a => a is GPrim)
  if !(meth.is_static && only_prims) {
    let typed_text = args.filter(a => a is Some(_)).map(a => a.unwrap_or(""))
    for i, v in gen.tparams {
      let name = method_moon[i]
      if !typed_text.iter().any(t => has_token(t, name)) {
        env.remove(v)
      }
    }
  }
  // Return.
  let mut ret : Bound? = None
  let mut ret_ty : String? = None
  if !meth.is_ctor {
    match gen.ret {
      GVar(v) =>
        match env.get(v) {
          Some(b) => {
            note(b)
            ret = Some(b)
            ret_ty = Some(b.ty)
          }
          None => ()
        }
      GClass(name, args) =>
        if name != "java/lang/String" &&
          name != "java/lang/CharSequence" &&
          class_gen(name).tparams.length() > 0 &&
          args.length() > 0 {
          let q = qual_type(name, config, pkg)
          if q != "@JniRuntime.JObject" {
            ret_ty = Some(render_arg(gen.ret, env, config, pkg))
          }
        }
      GArr(inner) =>
        match inner {
          GVar(_) | GClass(_, _) =>
            if gtype_mentions(inner, env.keys().collect()) ||
              generic_class(inner) {
              ret_ty = Some(
                "@JniRuntime.JObjectArray[" +
                render_arg(inner, env, config, pkg) +
                "]",
              )
            }
          _ => ()
        }
      _ => ()
    }
  }
  let vars : Array[String] = []
  for name in class_list {
    vars.push(
      if needs_bound.contains(name) {
        name + " : @JniRuntime.JavaObject"
      } else {
        name
      },
    )
  }
  // A method variable that no rendered position names would be an unused
  // type parameter (an error), so it is left out.
  let rendered : Array[String] = []
  match ret_ty {
    Some(t) => rendered.push(t)
    None => ()
  }
  for a in args {
    match a {
      Some(t) => rendered.push(t)
      None => ()
    }
  }
  for name in method_moon {
    if rendered.iter().any(t => has_token(t, name)) {
      vars.push(
        if needs_bound.contains(name) {
          name + " : @JniRuntime.JavaObject"
        } else {
          name
        },
      )
    }
  }
  { ret, ret_ty, args, views, vars, taken, }
}

///|
fn generic_class(t : GType) -> Bool {
  match t {
    GClass(name, args) =>
      args.length() > 0 && class_gen(name).tparams.length() > 0
    _ => false
  }
}

///|
/// Whether `name` occurs in `text` as a whole identifier.
fn has_token(text : String, name : String) -> Bool {
  let chars = text.to_array()
  let target = name.to_array()
  let is_id = fn(c : Char) {
    (c >= 'A' && c <= 'Z') ||
    (c >= 'a' && c <= 'z') ||
    (c >= '0' && c <= '9') ||
    c == '_'
  }
  let mut i = 0
  while i < chars.length() {
    if is_id(chars[i]) {
      let start = i
      while i < chars.length() && is_id(chars[i]) {
        i = i + 1
      }
      if i - start == target.length() {
        let mut same = true
        for k in 0..<target.length() {
          if chars[start + k] != target[k] {
            same = false
          }
        }
        if same && (start == 0 || chars[start - 1] != '.') {
          return true
        }
      }
    } else {
      i = i + 1
    }
  }
  false
}

///|
/// The field-descriptor pieces of a method descriptor's arguments.
fn desc_arg_texts(descriptor : String) -> Array[String] {
  let chars = descriptor.to_array()
  let out : Array[String] = []
  let mut i = 1
  while i < chars.length() && chars[i] != ')' {
    let start = i
    while chars[i] == '[' {
      i = i + 1
    }
    if chars[i] == 'L' {
      while chars[i] != ';' {
        i = i + 1
      }
    }
    i = i + 1
    out.push(String::from_array(chars[start:i]))
  }
  out
}

///|
/// `desc` with the `typing.views` substitutions applied, for rendering
/// parameter slots; the JNI member keeps the original descriptor.
fn view_desc(
  descriptor : String,
  desc : @JniEncode.MethodDesc,
  typing : Typing,
) -> @JniEncode.MethodDesc {
  if typing.views.iter().all(v => v is None) {
    return desc
  }
  let parts = desc_arg_texts(descriptor)
  if parts.length() != typing.views.length() {
    return desc
  }
  for i, v in typing.views {
    match v {
      Some(binary) => parts[i] = "L" + binary + ";"
      None => ()
    }
  }
  let ret_text = descriptor.to_array()
  let close = ret_text.search(')').unwrap_or(ret_text.length() - 1)
  let text = "(" + parts.join("") + String::from_array(ret_text[close:])
  match @JniEncode.MethodDesc::parse(text) {
    Ok(d) => d
    Err(_) => desc
  }
}
