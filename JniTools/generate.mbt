///|
let emit_schema : String = "9a-7"

///|
#borrow(path)
extern "C" fn jni_read_file(path : String) -> Bytes = "jni_read_file"

///|
#borrow(path, text)
extern "C" fn jni_write_text(path : String, text : String) -> Unit = "jni_write_text"

///|
#borrow(path)
extern "C" fn jni_mkdir(path : String) -> Int32 = "jni_mkdir"

///|
#borrow(target, linkpath)
extern "C" fn jni_symlink(target : String, linkpath : String) -> Int32 = "jni_symlink"

///|
#borrow(path)
extern "C" fn jni_file_fp(path : String) -> String = "jni_file_fp"

///|
extern "C" fn jni_now_ms() -> Int64 = "jni_now_ms"

///|
#borrow(root)
extern "C" fn jni_sources_fp(root : String) -> String = "jni_sources_fp"

///|
#borrow(key)
extern "C" fn jni_getenv(key : String) -> String = "jni_getenv"

///|
#borrow(dir)
extern "C" fn jni_list_hand_mbt(dir : String) -> String = "jni_list_hand_mbt"

///|
priv struct GenRequest {
  packages : Array[String]
  with_deps : Bool
  jobs : Int32
  merge_scc : Bool
  jar_path : String
  null_report : Bool
  /// `--jar-list FILE`: one class jar/aar per line (`-sources.jar` lines
  /// feed parameter names and Javadoc), all listed as generatable, with
  /// android.jar as the fallback. See scripts/gen-androidx.sh.
  jar_list : String
}

///|
pub fn run_generate(argv : Array[String]) -> Int32 {
  let mut ai = 0
  while ai < argv.length() {
    if argv[ai] == "--readmes" {
      println("readmes " + write_sdk_readmes().to_string())
      return 0
    }
    ai = ai + 1
  }
  let started = jni_now_ms()
  let req = parse_gen_args(argv)
  if req.packages.length() == 0 {
    println(
      "usage: moon run JniTools -- generate [Pkg...] [--with-deps] [-j N]",
    )
    return 1
  }
  let jar = if req.jar_path == "" { android_jar_path() } else { req.jar_path }
  let list = list_jars(req.jar_list)
  let fp = jni_file_fp(jar) + list.fp
  register_packages(req.packages)
  if fp == "" {
    println("generate: cannot read " + jar)
    return 1
  }
  let config = load_repo_config()
  let stamp = fp +
    "\n" +
    emit_schema +
    "\n" +
    config_key(config) +
    "\n" +
    join_args(req)
  let stamp_path = "generated/.run-stamp"
  let previous = text_of(jni_read_file(stamp_path))
  if previous == stamp {
    let elapsed = jni_now_ms() - started
    println(
      "generate hot " +
      elapsed.to_string() +
      " ms (stamp hit, " +
      req.packages.length().to_string() +
      " packages)",
    )
    return 0
  }
  let opened = if list.classes.length() > 0 {
    open_listed(list.classes)
  } else {
    open_index(req.jar_path)
  }
  match opened {
    None => {
      println("generate: cannot open " + jar)
      return 1
    }
    Some(index) => {
      let t_open = jni_now_ms()
      let api = ApiDb::parse(text_of(jni_read_file(sdk_api_xml())))
      let t_api = jni_now_ms()
      let full = req.packages
      let sources = sources_root()
      if req.with_deps {
        expand_deps(index, api, config, full)
      }
      if req.merge_scc {
        apply_merge(config)
      }
      apply_auto_layers(index, config, full)
      let t_deps = jni_now_ms()
      let groups = group_outputs(full, config)
      println(
        "profile open=" +
        (t_open - started).to_string() +
        " api=" +
        (t_api - t_open).to_string() +
        " deps=" +
        (t_deps - t_api).to_string() +
        " groups=" +
        groups.length().to_string(),
      )
      set_resolve_stamp(emit_schema + "\n" + config_key(config))
      let t_params = jni_now_ms()
      let params = if list.sources.length() > 0 {
        params_from_jars(index, list.sources, full)
      } else {
        cached_params(index, sources, full, req.jobs)
      }
      println("profile params " + (jni_now_ms() - t_params).to_string())
      if req.null_report {
        report_nulls(index, api, config, params)
        return 0
      }
      let failed = emit_groups(index, api, config, params, groups, req.jobs)
      if failed {
        println("generate: a worker failed")
        return 1
      }
      let refs = read_worker_refs(groups, config)
      let t_shell = jni_now_ms()
      emit_shells(index, config, full, refs)
      println("profile shells " + (jni_now_ms() - t_shell).to_string())
      mkdir_p("generated")
      write_text(stamp_path, stamp)
      let elapsed = jni_now_ms() - started
      println(
        "generate cold " +
        elapsed.to_string() +
        " ms packages=" +
        full.length().to_string() +
        " shells=" +
        refs.length().to_string() +
        " jobs=" +
        req.jobs.to_string(),
      )
      return 0
    }
  }
}

///|
fn parse_gen_args(argv : Array[String]) -> GenRequest {
  let packages : Array[String] = []
  let mut with_deps = false
  let mut jobs = 0
  let mut merge_scc = false
  let mut jar_path = ""
  let mut null_report = false
  let mut jar_list = ""
  let mut i = 0
  let mut seen = false
  while i < argv.length() {
    let arg = argv[i]
    if arg == "generate" {
      seen = true
    } else if seen && arg == "--with-deps" {
      with_deps = true
    } else if seen && arg == "--merge-scc" {
      merge_scc = true
    } else if seen && arg == "--null-report" {
      null_report = true
    } else if seen && arg == "--jar" && i + 1 < argv.length() {
      jar_path = argv[i + 1]
      i = i + 1
    } else if seen && arg == "--jar-list" && i + 1 < argv.length() {
      jar_list = argv[i + 1]
      i = i + 1
    } else if seen && arg == "-j" && i + 1 < argv.length() {
      jobs = parse_toml_int(argv[i + 1], 1)
      i = i + 1
    } else if seen && !starts_with(arg, "-") {
      packages.push(pkg_alias(arg))
    }
    i = i + 1
  }
  if jobs < 1 {
    jobs = jni_cpu_count()
  }
  { packages, with_deps, jobs, merge_scc, jar_path, null_report, jar_list, }
}

///|
extern "C" fn jni_cpu_count() -> Int32 = "jni_cpu_count"

///|
extern "C" fn jni_fork() -> Int32 = "jni_fork"

///|
extern "C" fn jni_waitpid(pid : Int32) -> Int32 = "jni_waitpid"

///|
extern "C" fn jni_exit_now(code : Int32) -> Unit = "jni_exit_now"

///|
fn open_index(jar_path : String) -> ClassIndex? {
  if jar_path == "" {
    return ClassIndex::open(android_jar_path())
  }
  match open_codegen_jar(jar_path) {
    None => None
    Some(primary) =>
      match ClassIndex::open(android_jar_path()) {
        None => Some(primary)
        Some(extra) => Some(primary.with_fallback(extra))
      }
  }
}

///|
fn open_codegen_jar(path : String) -> ClassIndex? {
  if ends_with(path, ".aar") {
    match Jar::open_path(path) {
      None => None
      Some(aar) =>
        match aar.nested("classes.jar") {
          None => None
          Some(inner) => Some(ClassIndex::from_jar(inner))
        }
    }
  } else {
    ClassIndex::open(path)
  }
}

///|
fn pkg_alias(name : String) -> String {
  if starts_with(name, "opraying/jni/") {
    slice_between(name, 13, name.length())
  } else if starts_with(name, "jni/") {
    slice_between(name, 4, name.length())
  } else {
    name
  }
}

///|
fn tier_pkg(pkg_name : String) -> String? {
  if pkg_name == "JavaLang" {
    Some("java/lang")
  } else if pkg_name == "Android" {
    Some("android")
  } else if pkg_name == "AndroidOs" {
    Some("android/os")
  } else if pkg_name == "AndroidContent" {
    Some("android/content")
  } else if pkg_name == "AndroidContentPm" {
    Some("android/content/pm")
  } else if pkg_name == "AndroidView" {
    Some("android/view")
  } else if pkg_name == "AndroidViewAccessibility" {
    Some("android/view/accessibility")
  } else if pkg_name == "AndroidViewAnimation" {
    Some("android/view/animation")
  } else if pkg_name == "AndroidViewInputmethod" {
    Some("android/view/inputmethod")
  } else if pkg_name == "AndroidWindow" {
    Some("android/window")
  } else if pkg_name == "AndroidWidget" {
    Some("android/widget")
  } else if pkg_name == "AndroidApp" {
    Some("android/app")
  } else if pkg_name == "AndroidAnimation" {
    Some("android/animation")
  } else if pkg_name == "AndroidGraphics" {
    Some("android/graphics")
  } else if pkg_name == "AndroidGraphicsFonts" {
    Some("android/graphics/fonts")
  } else if pkg_name == "AndroidUtil" {
    Some("android/util")
  } else if pkg_name == "JavaUtil" {
    Some("java/util")
  } else if pkg_name == "JavaIo" {
    Some("java/io")
  } else if pkg_name == "JavaNet" {
    Some("java/net")
  } else if pkg_name == "JavaNio" {
    Some("java/nio")
  } else if pkg_name == "JavaNioCharset" {
    Some("java/nio/charset")
  } else if pkg_name == "JavaNioFile" {
    Some("java/nio/file")
  } else if pkg_name == "JavaxNetSsl" {
    Some("javax/net/ssl")
  } else if pkg_name == "JavaSecurity" {
    Some("java/security")
  } else if pkg_name == "JavaxCrypto" {
    Some("javax/crypto")
  } else if pkg_name == "JavaxCryptoSpec" {
    Some("javax/crypto/spec")
  } else if pkg_name == "AndroidSecurityKeystore" {
    Some("android/security/keystore")
  } else if pkg_name == "AndroidIcuText" {
    Some("android/icu/text")
  } else if pkg_name == "AndroidIcuNumber" {
    Some("android/icu/number")
  } else if pkg_name == "OrgJson" {
    Some("org/json")
  } else if pkg_name == "AndroidText" {
    Some("android/text")
  } else if pkg_name == "AndroidTextStyle" {
    Some("android/text/style")
  } else if pkg_name == "AndroidTextMethod" {
    Some("android/text/method")
  } else if pkg_name == "AndroidGraphicsDrawable" {
    Some("android/graphics/drawable")
  } else if pkg_name == "AndroidContentRes" {
    Some("android/content/res")
  } else if pkg_name == "AndroidNet" {
    Some("android/net")
  } else if pkg_name == "AndroidWebkit" {
    Some("android/webkit")
  } else if pkg_name == "AndroidMedia" {
    Some("android/media")
  } else if pkg_name == "AndroidProvider" {
    Some("android/provider")
  } else if pkg_name == "AndroidDatabase" {
    Some("android/database")
  } else if pkg_name == "AndroidDatabaseSqlite" {
    Some("android/database/sqlite")
  } else if pkg_name == "ComAndroidBillingclientApi" {
    Some("com/android/billingclient/api")
  } else {
    requested_pkgs.get(pkg_name)
  }
}

///|
/// Packages named on the command line that are not platform tiers
/// (`AndroidxRecyclerviewWidget` → `androidx/recyclerview/widget`).
let requested_pkgs : Map[String, String] = Map([])

///|
fn register_packages(aliases : Array[String]) -> Unit {
  for name in aliases {
    if tier_pkg(name) is None {
      requested_pkgs.set(name, pkg_of_alias(name))
    }
  }
}

///|
/// Inverse of `default_package` for all-lower-case package segments:
/// split before each upper-case letter (`AndroidxViewpager2Widget` →
/// `androidx/viewpager2/widget`).
fn pkg_of_alias(name : String) -> String {
  let buf = StringBuilder()
  for i, c in name.to_array() {
    if c >= 'A' && c <= 'Z' {
      if i > 0 {
        buf.write_char('/')
      }
      buf.write_char(c.to_ascii_lowercase())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
priv struct JarList {
  classes : Array[String]
  sources : Array[String]
  fp : String
}

///|
fn list_jars(path : String) -> JarList {
  if path == "" {
    return { classes: [], sources: [], fp: "", }
  }
  let classes : Array[String] = []
  let sources : Array[String] = []
  let fp = StringBuilder()
  for line in split_lines(text_of(jni_read_file(path))) {
    let item = trim(line)
    if item == "" || item.has_prefix("#") {
      continue
    }
    fp.write_string(" " + jni_file_fp(item))
    if item.has_suffix("-sources.jar") {
      sources.push(item)
    } else if item.has_suffix(".jar") || item.has_suffix(".aar") {
      classes.push(item)
    }
  }
  { classes, sources, fp: fp.to_string(), }
}

///|
/// All listed jars/aars as one generatable index (first jar naming a class
/// wins, so list newer artifacts first), android.jar as the fallback.
fn open_listed(paths : Array[String]) -> ClassIndex? {
  let mut index : ClassIndex? = None
  for path in paths {
    match open_codegen_jar(path) {
      None => println("generate: skipping unreadable " + path)
      Some(one) =>
        index = match index {
          None => Some(one)
          Some(have) => Some(have.with_listed(one))
        }
    }
  }
  match (index, ClassIndex::open(android_jar_path())) {
    (Some(have), Some(platform)) => Some(have.with_fallback(platform))
    (have, _) => have
  }
}

///|
/// Parameter names and Javadoc from `-sources.jar` files (Java sources;
/// Kotlin sources are skipped and fall back to the class files'
/// `LocalVariableTable`).
fn params_from_jars(
  index : ClassIndex,
  jars : Array[String],
  aliases : Array[String],
) -> ParamIndex {
  // Start from the platform run's SDK-source names (forwards to platform
  // ancestors such as `View` reuse them); empty when it has not run.
  let params = match
    load_param_cache("generated/.param-cache", jni_sources_fp(sources_root())) {
    Some(platform) => platform
    None => ParamIndex::empty()
  }
  let opened : Array[Jar] = []
  let where_ : Map[String, (Int32, Int32)] = Map([])
  for path in jars {
    match Jar::open_path(path) {
      None => ()
      Some(jar) => {
        let k = opened.length()
        opened.push(jar)
        for e in 0..<jar.count() {
          let name = jar.name_at(e)
          if name.has_suffix(".java") && where_.get(name) is None {
            where_.set(name, (k, e))
          }
        }
      }
    }
  }
  let seen : Map[String, Bool] = Map([])
  for each in aliases {
    match tier_pkg(each) {
      None => ()
      Some(pkg) =>
        for name in classes_in(index, pkg) {
          let outer = cut_dollar(name)
          if seen.get(outer) is None {
            seen.set(outer, true)
            match where_.get(outer + ".java") {
              Some((k, e)) =>
                params.add_source(outer, text_of(opened[k].bytes_at(e)))
              None => ()
            }
          }
        }
    }
  }
  borrow_override_names(index, params, aliases)
  params
}

///|
/// Abstract and interface methods carry no `LocalVariableTable`, and Kotlin
/// sources are not scanned: take the names every concrete method with the
/// same name and descriptor in the artifacts agrees on
/// (`Lifecycle.addObserver` gets `LifecycleRegistry.addObserver`'s
/// `observer`).
fn borrow_override_names(
  index : ClassIndex,
  params : ParamIndex,
  aliases : Array[String],
) -> Unit {
  let agreed : Map[String, Array[String]] = Map([])
  let clash : Map[String, Bool] = Map([])
  for name in cached_class_names(index) {
    match index.load(name) {
      None => ()
      Some(file) =>
        for m in file.methods {
          if m.param_names.length() > 0 &&
            m.param_names.iter().all(n => n != "") {
            let key = m.name + "\n" + m.descriptor
            match agreed.get(key) {
              None =>
                if clash.get(key) is None {
                  agreed.set(key, m.param_names)
                }
              Some(have) =>
                if have != m.param_names {
                  agreed.remove(key)
                  clash.set(key, true)
                }
            }
          }
        }
    }
  }
  for each in aliases {
    match tier_pkg(each) {
      None => ()
      Some(pkg) =>
        for name in classes_in(index, pkg) {
          match index.load(name) {
            None => ()
            Some(file) =>
              for m in file.methods {
                if m.param_names.length() == 0 && !m.descriptor.has_prefix("()") {
                  match agreed.get(m.name + "\n" + m.descriptor) {
                    Some(names) =>
                      if params.lookup_exact(name, m.name, m.descriptor) is None {
                        params.by_key.set(
                          name +
                          "\n" +
                          m.name +
                          "\n" +
                          arg_descriptor(m.descriptor),
                          names,
                        )
                      }
                    None => ()
                  }
                }
              }
          }
        }
    }
  }
}

///|
fn apply_auto_layers(
  index : ClassIndex,
  config : TransConfig,
  aliases : Array[String],
) -> Unit {
  let pkgs : Array[String] = []
  let mut i = 0
  while i < aliases.length() {
    match tier_pkg(aliases[i]) {
      Some(pkg) => if !list_has(pkgs, pkg) { pkgs.push(pkg) }
      None => ()
    }
    i = i + 1
  }
  // Packages outside the built-in tiers (androidx, Material) sit above the
  // platform: their run gets the platform's own order first, so platform
  // ancestors are lower layers (typed references, forwards) exactly as in
  // the platform run.
  let base : Array[String] = []
  if aliases.iter().any(a => requested_pkgs.get(a) is Some(_)) {
    let platform = platform_aliases
      .filter_map(tier_pkg)
      .filter(p => !pkgs.contains(p))
    match ClassIndex::open(android_jar_path()) {
      Some(jar) => {
        let (order, _) = layer_order(jar, jar.binaries_unsorted(), platform, 1)
        base.append(order)
      }
      None => ()
    }
  }
  let cache_key = "v3 " + join_pkgs(base) + " | " + join_pkgs(pkgs)
  let cached = text_of(jni_read_file("generated/.layer-cache"))
  let cached_lines = split_lines(cached)
  if cached_lines.length() >= 3 && cached_lines[0] == cache_key {
    config.layers = split_spaces(cached_lines[1])
    println(cached_lines[2])
    return
  }
  // The platform order predates inheritance weighting; keep it stable.
  let weight = if base.length() > 0 { inherit_weight } else { 1 }
  let (order, line) = layer_order(
    index,
    cached_class_names(index),
    pkgs,
    weight,
  )
  let layers = base.copy()
  layers.append(order)
  config.layers = layers
  println(line)
  mkdir_p("generated")
  write_text(
    "generated/.layer-cache",
    cache_key + "\n" + join_pkgs(layers) + "\n" + line + "\n",
  )
}

///|
/// Weight of a supertype edge when ordering androidx layers: a truncated
/// supertype costs the `IsX` impl and every inherited forward.
let inherit_weight : Int32 = 25

///|
/// The built-in platform tiers (`ComAndroidBillingclientApi` is generated
/// in its own run and is not a layer).
let platform_aliases : Array[String] = [
  "JavaLang", "Android", "AndroidOs", "AndroidContent", "AndroidContentPm", "AndroidView",
  "AndroidViewAccessibility", "AndroidViewAnimation", "AndroidViewInputmethod", "AndroidWindow",
  "AndroidWidget", "AndroidApp", "AndroidAnimation", "AndroidGraphics", "AndroidGraphicsFonts",
  "AndroidUtil", "JavaUtil", "JavaIo", "JavaNet", "JavaNio", "JavaNioCharset", "JavaNioFile",
  "JavaxNetSsl", "JavaSecurity", "JavaxCrypto", "JavaxCryptoSpec", "AndroidSecurityKeystore",
  "AndroidIcuText", "AndroidIcuNumber", "OrgJson", "AndroidText", "AndroidTextStyle",
  "AndroidTextMethod", "AndroidGraphicsDrawable", "AndroidContentRes", "AndroidNet",
  "AndroidWebkit", "AndroidMedia", "AndroidProvider", "AndroidDatabase", "AndroidDatabaseSqlite",
]

///|
/// Least-back-edge order of `pkgs` from their public signatures, plus the
/// `layer trunc` profile line.
fn layer_order(
  index : ClassIndex,
  all : Array[String],
  pkgs : Array[String],
  super_weight : Int32,
) -> (Array[String], String) {
  let weights = @hashmap.HashMap::HashMap([])
  let mut slots = 0
  let mut i = 0
  while i < pkgs.length() {
    let names = filter_package(all, pkgs[i])
    let mut j = 0
    while j < names.length() {
      match index.load(names[j]) {
        None => ()
        Some(file) =>
          if (file.access & 0x0001) != 0 {
            // A truncated supertype loses the `IsX` impl and every inherited
            // forward, not one slot: weigh it like many signature mentions.
            for _ in 0..<super_weight {
              note_type_edge(weights, pkgs, pkgs[i], file.super_class)
            }
            let mut k = 0
            while k < file.interfaces.length() {
              for _ in 0..<super_weight {
                note_type_edge(weights, pkgs, pkgs[i], file.interfaces[k])
              }
              k = k + 1
            }
            k = 0
            while k < file.methods.length() {
              if method_visible(file.methods[k].access) &&
                file.methods[k].name != "<clinit>" {
                slots = slots +
                  count_desc_edges(
                    weights,
                    pkgs,
                    pkgs[i],
                    file.methods[k].descriptor,
                  )
              }
              k = k + 1
            }
            k = 0
            while k < file.fields.length() {
              if (file.fields[k].access & 0x0001) != 0 ||
                (file.fields[k].access & 0x0004) != 0 {
                slots = slots +
                  count_desc_edges(
                    weights,
                    pkgs,
                    pkgs[i],
                    file.fields[k].descriptor,
                  )
              }
              k = k + 1
            }
          }
      }
      j = j + 1
    }
    i = i + 1
  }
  let order = least_back_order(pkgs, weights)
  preserve_frozen_order(order)
  // `JavaLang`, `JavaIo`, `JavaNet`, `JavaUtil`, `JavaxNetSsl`, etc. already
  // expose `@JavaSecurity.*` types in their frozen baselines; keeping
  // `java/security` below `java/lang` avoids import cycles and breaking diffs.
  pin_layer_before(order, "java/security", "java/lang")
  // Let `JavaxCrypto` import `JavaxCryptoSpec` (`SecretKeySpec`, `GCMParameterSpec`, `PBEKeySpec`).
  pin_layer_before(order, "javax/crypto/spec", "javax/crypto")
  // `AndroidView` (`Window::{media_controller,set_media_controller}`) and
  // `AndroidHardwareCamera2` (`DngCreator::set_location`) already expose
  // `@AndroidMediaSession.*` and `@AndroidLocation.*` in frozen baselines.
  pin_layer_before(order, "android/media/session", "android/view")
  pin_layer_before(order, "android/location", "android/hardware/camera2")
  let trunc = back_total(order, weights)
  let line = "layer trunc " +
    trunc.to_string() +
    "/" +
    slots.to_string() +
    " order " +
    join_pkgs(order)
  (order, line)
}

///|
let frozen_platform_order : Array[String] = [
  "java/lang", "java/nio", "android", "org/json", "java/nio/charset", "java/io",
  "java/util", "java/net", "android/util", "android/os", "android/net", "android/content/res",
  "android/graphics", "android/graphics/drawable", "android/content", "android/database",
  "android/window", "android/view", "android/text", "android/graphics/fonts", "android/content/pm",
  "android/animation", "android/view/accessibility", "android/database/sqlite", "javax/net/ssl",
  "java/nio/file", "android/text/style", "android/view/inputmethod", "android/webkit",
  "android/provider", "android/view/animation", "android/media", "android/widget",
  "android/app", "android/text/method",
]

///|
fn preserve_frozen_order(order : Array[String]) -> Unit {
  let present : Array[String] = []
  for p in frozen_platform_order {
    if list_has(order, p) {
      present.push(p)
    }
  }
  let mut k = 0
  for i in 0..<order.length() {
    if list_has(present, order[i]) {
      order[i] = present[k]
      k = k + 1
    }
  }
}

///|
fn pin_layer_before(
  order : Array[String],
  early : String,
  anchor : String,
) -> Unit {
  let mut early_idx = -1
  let mut anchor_idx = -1
  for i, pkg in order {
    if pkg == early {
      early_idx = i
    } else if pkg == anchor {
      anchor_idx = i
    }
  }
  if early_idx >= 0 && anchor_idx >= 0 && early_idx > anchor_idx {
    ignore(order.remove(early_idx))
    order.insert(anchor_idx, early)
  }
}

///|
fn split_spaces(text : String) -> Array[String] {
  let chars = text.to_array()
  let out : Array[String] = []
  let mut buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == ' ' {
      if buf.length() > 0 {
        out.push(buf.to_string())
        buf = StringBuilder()
      }
    } else {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  if buf.length() > 0 {
    out.push(buf.to_string())
  }
  out
}

///|
fn note_type_edge(
  weights : @hashmap.HashMap[String, Int32],
  pkgs : Array[String],
  src : String,
  binary : String,
) -> Unit {
  if binary == "" {
    return
  }
  let dst = binary_package(binary)
  if dst != src && list_has(pkgs, dst) {
    add_weight(weights, src, dst)
  }
}

///|
fn count_desc_edges(
  weights : @hashmap.HashMap[String, Int32],
  pkgs : Array[String],
  src : String,
  desc : String,
) -> Int32 {
  let chars = desc.to_array()
  let mut n = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == 'L' {
      let buf = StringBuilder()
      i = i + 1
      while i < chars.length() && chars[i] != ';' {
        buf.write_char(chars[i])
        i = i + 1
      }
      let binary = buf.to_string()
      if binary != "java/lang/String" {
        n = n + 1
        note_type_edge(weights, pkgs, src, binary)
      }
    }
    i = i + 1
  }
  n
}

///|
fn add_weight(
  weights : @hashmap.HashMap[String, Int32],
  src : String,
  dst : String,
) -> Unit {
  let key = src + "\n" + dst
  let n = match weights.get(key) {
    Some(have) => have
    None => 0
  }
  weights.set(key, n + 1)
}

///|
fn edge_weight(
  weights : @hashmap.HashMap[String, Int32],
  src : String,
  dst : String,
) -> Int32 {
  match weights.get(src + "\n" + dst) {
    Some(n) => n
    None => 0
  }
}

///|
fn least_back_order(
  pkgs : Array[String],
  weights : @hashmap.HashMap[String, Int32],
) -> Array[String] {
  let mut remaining : Array[String] = []
  let mut i = 0
  while i < pkgs.length() {
    remaining.push(pkgs[i])
    i = i + 1
  }
  let order : Array[String] = []
  while remaining.length() > 0 {
    let mut best = 0
    let mut best_score = 1000000000
    i = 0
    while i < remaining.length() {
      let mut score = 0
      let mut j = 0
      while j < remaining.length() {
        if j != i {
          score = score + edge_weight(weights, remaining[i], remaining[j])
        }
        j = j + 1
      }
      if score < best_score ||
        (score == best_score && str_cmp(remaining[i], remaining[best]) < 0) {
        best = i
        best_score = score
      }
      i = i + 1
    }
    order.push(remaining[best])
    let next : Array[String] = []
    i = 0
    while i < remaining.length() {
      if i != best {
        next.push(remaining[i])
      }
      i = i + 1
    }
    remaining = next
  }
  let mut improved = true
  let mut round = 0
  while improved && round < 4 {
    improved = false
    round = round + 1
    let mut a = 0
    while a < order.length() {
      let mut b = a + 1
      while b < order.length() {
        let before = back_total(order, weights)
        let tmp = order[a]
        order[a] = order[b]
        order[b] = tmp
        if back_total(order, weights) >= before {
          order[b] = order[a]
          order[a] = tmp
        } else {
          improved = true
        }
        b = b + 1
      }
      a = a + 1
    }
  }
  order
}

///|
fn back_total(
  order : Array[String],
  weights : @hashmap.HashMap[String, Int32],
) -> Int32 {
  let mut n = 0
  let mut i = 0
  while i < order.length() {
    let mut j = i + 1
    while j < order.length() {
      n = n + edge_weight(weights, order[i], order[j])
      j = j + 1
    }
    i = i + 1
  }
  n
}

///|
fn join_pkgs(order : Array[String]) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < order.length() {
    if i > 0 {
      buf.write_char(' ')
    }
    buf.write_string(order[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn alias_of_pkg(pkg : String) -> String {
  if pkg == "java/lang" {
    "JavaLang"
  } else if pkg == "android/os" {
    "AndroidOs"
  } else if pkg == "android/content" {
    "AndroidContent"
  } else if pkg == "android/view" {
    "AndroidView"
  } else if pkg == "android/widget" {
    "AndroidWidget"
  } else if pkg == "android/app" {
    "AndroidApp"
  } else if pkg == "android/graphics" {
    "AndroidGraphics"
  } else if pkg == "android/util" {
    "AndroidUtil"
  } else {
    default_package(pkg)
  }
}

///|
fn expand_deps(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  full : Array[String],
) -> Unit {
  let mut rounds = 0
  while rounds < 4 {
    let refs : Array[String] = []
    let mut i = 0
    while i < full.length() {
      collect_pkg_refs(index, api, config, full[i], refs)
      i = i + 1
    }
    let mut added = false
    i = 0
    while i < refs.length() {
      let pkg_name = alias_of_pkg(binary_package(refs[i]))
      if tier_pkg(pkg_name) is Some(_) && !list_has(full, pkg_name) {
        full.push(pkg_name)
        added = true
      }
      i = i + 1
    }
    if !added {
      break
    }
    rounds = rounds + 1
  }
}

///|
fn output_alias(cli : String, config : TransConfig) -> String {
  match tier_pkg(cli) {
    None => cli
    Some(pkg) => config.package_name(pkg)
  }
}

///|
fn group_outputs(
  full : Array[String],
  config : TransConfig,
) -> Array[Array[String]] {
  let order : Array[String] = []
  let mut i = 0
  while i < full.length() {
    let out_name = output_alias(full[i], config)
    if !list_has(order, out_name) {
      order.push(out_name)
    }
    i = i + 1
  }
  let groups : Array[Array[String]] = []
  i = 0
  while i < order.length() {
    let members : Array[String] = []
    let mut j = 0
    while j < full.length() {
      if output_alias(full[j], config) == order[i] {
        members.push(full[j])
      }
      j = j + 1
    }
    groups.push(members)
    i = i + 1
  }
  groups
}

///|
fn apply_merge(config : TransConfig) -> Unit {
  let core = [
    "android/os", "android/util", "android/graphics", "android/content", "android/view",
  ]
  let ui = ["android/widget", "android/app"]
  let mut i = 0
  while i < core.length() {
    config.packages.set(core[i], "AndroidCore")
    i = i + 1
  }
  i = 0
  while i < ui.length() {
    config.packages.set(ui[i], "AndroidUi")
    i = i + 1
  }
}

///|
fn write_ref_list(path : String, refs : Array[String]) -> Unit {
  let buf = StringBuilder()
  let mut i = 0
  while i < refs.length() {
    buf.write_string(refs[i] + "\n")
    i = i + 1
  }
  write_text(path, buf.to_string())
}

///|
fn read_worker_refs(
  groups : Array[Array[String]],
  config : TransConfig,
) -> Array[String] {
  let refs : Array[String] = []
  let mut i = 0
  while i < groups.length() {
    if groups[i].length() > 0 {
      let alias_name = output_alias(groups[i][0], config)
      let mut text = text_of(jni_read_file("generated/.refs-" + alias_name))
      text = text +
        text_of(jni_read_file("generated/.refs-" + alias_name + "-0"))
      text = text +
        text_of(jni_read_file("generated/.refs-" + alias_name + "-1"))
      let lines = split_lines(text)
      let mut j = 0
      while j < lines.length() {
        push_type(lines[j], refs)
        j = j + 1
      }
    }
    i = i + 1
  }
  refs
}

///|
fn emit_one_group(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  params : ParamIndex,
  members : Array[String],
  shard : Int32,
  shards : Int32,
) -> Unit {
  let t0 = jni_now_ms()
  let imports : Array[String] = ["JniRuntime"]
  let refs : Array[String] = []
  let mut i = 0
  while i < members.length() {
    emit_package(
      index,
      api,
      config,
      params,
      members[i],
      refs,
      imports,
      shard,
      shards,
    )
    i = i + 1
  }
  if members.length() > 0 {
    let alias_name = output_alias(members[0], config)
    if shards <= 1 {
      write_moon_pkg(alias_name, imports)
      write_ref_list("generated/.refs-" + alias_name, refs)
    } else {
      write_ref_list(
        "generated/.refs-" + alias_name + "-" + shard.to_string(),
        refs,
      )
      write_import_list(
        "generated/.imports-" + alias_name + "-" + shard.to_string(),
        imports,
      )
    }
  }
  let label = if members.length() == 0 {
    "?"
  } else {
    output_alias(members[0], config)
  }
  println(
    "profile worker " + label + " emit=" + (jni_now_ms() - t0).to_string(),
  )
}

///|
fn class_count(index : ClassIndex, members : Array[String]) -> Int32 {
  let mut n = 0
  let mut i = 0
  while i < members.length() {
    match tier_pkg(members[i]) {
      None => ()
      Some(pkg) => n = n + classes_in(index, pkg).length()
    }
    i = i + 1
  }
  n
}

///|
fn emit_groups(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  params : ParamIndex,
  groups : Array[Array[String]],
  jobs : Int32,
) -> Bool {
  let work_group : Array[Int32] = []
  let work_shard : Array[Int32] = []
  let work_shards : Array[Int32] = []
  let mut g = 0
  while g < groups.length() {
    let shards = if class_count(index, groups[g]) >= 120 { 2 } else { 1 }
    let mut s = 0
    while s < shards {
      work_group.push(g)
      work_shard.push(s)
      work_shards.push(shards)
      s = s + 1
    }
    g = g + 1
  }
  if jobs <= 1 || work_group.length() <= 1 {
    let mut i = 0
    while i < work_group.length() {
      emit_one_group(
        index,
        api,
        config,
        params,
        groups[work_group[i]],
        work_shard[i],
        work_shards[i],
      )
      i = i + 1
    }
    finish_sharded_pkgs(groups, config, work_group, work_shards)
    return false
  }
  let mut next = 0
  let mut live : Array[Int32] = []
  let mut failed = false
  while (!failed && next < work_group.length()) || live.length() > 0 {
    while next < work_group.length() && live.length() < jobs && !failed {
      let pid = jni_fork()
      if pid == 0 {
        emit_one_group(
          index,
          api,
          config,
          params,
          groups[work_group[next]],
          work_shard[next],
          work_shards[next],
        )
        jni_exit_now(0)
      } else if pid > 0 {
        live.push(pid)
        next = next + 1
      } else {
        println("generate: fork failed, running inline")
        emit_one_group(
          index,
          api,
          config,
          params,
          groups[work_group[next]],
          work_shard[next],
          work_shards[next],
        )
        next = next + 1
      }
    }
    if live.length() > 0 {
      let st = jni_waitpid(live[0])
      if st != 0 {
        failed = true
      }
      let rest : Array[Int32] = []
      let mut k = 1
      while k < live.length() {
        rest.push(live[k])
        k = k + 1
      }
      live = rest
    }
  }
  finish_sharded_pkgs(groups, config, work_group, work_shards)
  failed
}

///|
fn finish_sharded_pkgs(
  groups : Array[Array[String]],
  config : TransConfig,
  work_group : Array[Int32],
  work_shards : Array[Int32],
) -> Unit {
  let mut i = 0
  while i < work_group.length() {
    if work_shards[i] > 1 && groups[work_group[i]].length() > 0 {
      let alias_name = output_alias(groups[work_group[i]][0], config)
      let imports : Array[String] = ["JniRuntime"]
      let mut s = 0
      while s < work_shards[i] {
        let text = text_of(
          jni_read_file(
            "generated/.imports-" + alias_name + "-" + s.to_string(),
          ),
        )
        let lines = split_lines(text)
        let mut j = 0
        while j < lines.length() {
          if lines[j] != "" && !list_has(imports, lines[j]) {
            imports.push(lines[j])
          }
          j = j + 1
        }
        s = s + 1
      }
      write_moon_pkg(alias_name, imports)
    }
    i = i + 1
  }
}

///|
fn write_import_list(path : String, imports : Array[String]) -> Unit {
  let buf = StringBuilder()
  let mut i = 0
  while i < imports.length() {
    buf.write_string(imports[i] + "\n")
    i = i + 1
  }
  write_text(path, buf.to_string())
}

///|
fn emit_package(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  params : ParamIndex,
  cli_name : String,
  refs : Array[String],
  imports : Array[String],
  shard : Int32,
  shards : Int32,
) -> Unit {
  match tier_pkg(cli_name) {
    None => println("generate: unknown package " + cli_name)
    Some(pkg) => {
      let names = classes_in(index, pkg)
      let pkg_name = config.package_name(pkg)
      write_package_readme(pkg_name, slashes_to_dots(pkg))
      let dir = "generated/" + pkg_name
      mkdir_p("generated")
      mkdir_p(dir)
      mkdir_p(pkg_name)
      let mut i = 0
      while i < names.length() {
        if shards > 1 && i % shards != shard {
          i = i + 1
          continue
        }
        match index.load(names[i]) {
          None => ()
          Some(file) =>
            if (file.access & 0x0001) != 0 {
              push_type(file.super_class, refs)
              let mut j = 0
              while j < file.interfaces.length() {
                push_type(file.interfaces[j], refs)
                j = j + 1
              }
              // Every ancestor gets an `IsX` impl, so each needs a type
              // (a shell when its package is not generated).
              for a in collect_ancestors(index, names[i]) {
                if is_public_class(index, a) {
                  push_type(a, refs)
                }
              }
              j = 0
              while j < file.methods.length() {
                scan_desc(file.methods[j].descriptor, refs)
                // Type arguments (`List[@JavaLang.JString]`) name classes too.
                match parse_method_sig(file.methods[j].signature) {
                  Some(gen) => {
                    let bins : Array[String] = []
                    gtype_binaries(gen.ret, bins)
                    for a in gen.args {
                      gtype_binaries(a, bins)
                    }
                    for b in bins {
                      push_type(b, refs)
                    }
                  }
                  None => ()
                }
                j = j + 1
              }
              match parse_class_sig(file.signature) {
                Some(gen) => {
                  let bins : Array[String] = []
                  for s in gen.supers {
                    gtype_binaries(s, bins)
                  }
                  for b in bins {
                    push_type(b, refs)
                  }
                }
                None => ()
              }
              j = 0
              while j < file.fields.length() {
                scan_desc(file.fields[j].descriptor, refs)
                j = j + 1
              }
              let src = emit_declared(index, api, names[i], config, params)
              if src != "" {
                let file_name = config.type_name(names[i]) + ".generated.mbt"
                write_text(dir + "/" + file_name, src)
                ignore(
                  jni_symlink(
                    "../" + dir + "/" + file_name,
                    pkg_name + "/" + file_name,
                  ),
                )
                note_imports(src, imports, pkg_name)
              }
              match subclass_spec_for(index, api, names[i], config) {
                None => ()
                Some(spec) => {
                  mkdir_p("generated/stubs")
                  write_text(
                    "generated/stubs/" +
                    pkg_name +
                    "__" +
                    config.type_name(names[i]) +
                    ".stub",
                    spec.to_text(),
                  )
                }
              }
            }
        }
        i = i + 1
      }
      println("generate " + pkg_name + " classes=" + names.length().to_string())
    }
  }
}

///|
fn emit_shells(
  index : ClassIndex,
  config : TransConfig,
  full : Array[String],
  refs : Array[String],
) -> Unit {
  let seen = @hashmap.HashMap::HashMap([])
  let imports_of = @hashmap.HashMap::HashMap([])
  let java_of = @hashmap.HashMap::HashMap([])
  let shell_skip = @hashmap.HashMap::HashMap([])
  let mut i = 0
  while i < refs.length() {
    let binary = refs[i]
    let pkg_name = alias_of_pkg(binary_package(binary))
    if !list_has(full, pkg_name) &&
      shell_skip.get(pkg_name) is None &&
      tier_pkg(pkg_name) is Some(_) {
      shell_skip.set(pkg_name, 1)
    }
    if !list_has(full, pkg_name) &&
      shell_skip.get(pkg_name) is None &&
      !seen.contains(binary) {
      seen.set(binary, 1)
      match index.load(binary) {
        None => ()
        Some(file) => {
          let ancestors = collect_ancestors(index, binary)
          let mut k = 0
          while k < ancestors.length() {
            if binary_package(ancestors[k]) == binary_package(binary) {
              push_type(ancestors[k], refs)
            }
            k = k + 1
          }
          let dir = "generated/" + pkg_name
          let file_name = config.type_name(binary) + ".generated.mbt"
          let existing = text_of(jni_read_file(dir + "/" + file_name))
          if existing.contains("let m_") || existing.contains("/// Docs:") {
            shell_skip.set(pkg_name, 1)
            i = i + 1
            continue
          }
          let src = emit_name_shell(index, file, config)
          mkdir_p("generated")
          mkdir_p(dir)
          mkdir_p(pkg_name)
          write_text(dir + "/" + file_name, src)
          ignore(
            jni_symlink(
              "../" + dir + "/" + file_name,
              pkg_name + "/" + file_name,
            ),
          )
          java_of.set(pkg_name, slashes_to_dots(binary_package(binary)))
          match imports_of.get(pkg_name) {
            None => {
              let imports : Array[String] = ["JniRuntime"]
              note_imports(src, imports, pkg_name)
              imports_of.set(pkg_name, imports)
            }
            Some(imports) => note_imports(src, imports, pkg_name)
          }
        }
      }
    }
    i = i + 1
  }
  let rows = imports_of.to_array()
  i = 0
  while i < rows.length() {
    // Shell packages are shared by several runs (platform, billing,
    // androidx): keep the imports earlier runs' shells still need.
    write_moon_pkg(rows[i].0, merge_imports(rows[i].0, rows[i].1))
    match java_of.get(rows[i].0) {
      Some(java) => write_package_readme(rows[i].0, java)
      None => ()
    }
    i = i + 1
  }
}

///|
let class_names_cache : @ref.Ref[Array[String]] = @ref.Ref([])

///|
fn cached_class_names(index : ClassIndex) -> Array[String] {
  if class_names_cache.val.length() == 0 {
    class_names_cache.val = index.binaries_unsorted()
  }
  class_names_cache.val
}

///|
fn report_nulls(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  params : ParamIndex,
) -> Unit {
  let tier1 = [
    "JavaLang", "AndroidOs", "AndroidUtil", "AndroidGraphics", "AndroidContent",
    "AndroidView", "AndroidWidget", "AndroidApp",
  ]
  let mut total = 0
  let mut jar_unknown = 0
  let mut unknown = 0
  let counts = @hashmap.HashMap::HashMap([])
  let mut p = 0
  while p < tier1.length() {
    match tier_pkg(tier1[p]) {
      None => ()
      Some(pkg) => {
        let names = classes_in(index, pkg)
        let mut c = 0
        while c < names.length() {
          match resolve_class(index, api, names[c], config) {
            None => ()
            Some(ir) => {
              let mut m = 0
              while m < ir.methods.length() {
                let meth = ir.methods[m]
                if meth.declared == ir.binary &&
                  !meth.is_ctor &&
                  returns_ref(meth.descriptor) {
                  total = total + 1
                  if meth.ret_null is Unknown {
                    jar_unknown = jar_unknown + 1
                  }
                  if ret_kind(meth, config, params) is Unknown {
                    unknown = unknown + 1
                    let key = meth.declared +
                      " " +
                      meth.name +
                      " " +
                      meth.descriptor
                    let n = match counts.get(key) {
                      Some(have) => have + 1
                      None => 1
                    }
                    counts.set(key, n)
                  }
                }
                m = m + 1
              }
            }
          }
          c = c + 1
        }
      }
    }
    p = p + 1
  }
  println(
    "null tier1 object-returns jar-unknown " +
    jar_unknown.to_string() +
    "/" +
    total.to_string() +
    " after " +
    unknown.to_string() +
    "/" +
    total.to_string(),
  )
  let rows = counts.to_array()
  let mut n = 0
  while n < 30 && n < rows.length() {
    let mut best = n
    let mut j = n + 1
    while j < rows.length() {
      if rows[j].1 > rows[best].1 {
        best = j
      }
      j = j + 1
    }
    let swap = rows[n]
    rows[n] = rows[best]
    rows[best] = swap
    println("null-top " + rows[n].1.to_string() + " " + rows[n].0)
    n = n + 1
  }
}

///|
fn returns_ref(desc : String) -> Bool {
  let chars = desc.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == ')' {
      if i + 1 < chars.length() {
        let c = chars[i + 1]
        return c == 'L' || c == '['
      }
      return false
    }
    i = i + 1
  }
  false
}

///|
fn classes_in(index : ClassIndex, pkg : String) -> Array[String] {
  filter_package(cached_class_names(index), pkg)
}

///|
fn filter_package(all : Array[String], pkg : String) -> Array[String] {
  let out : Array[String] = []
  let prefix = pkg + "/"
  let mut i = 0
  while i < all.length() {
    let name = all[i]
    if starts_with(name, prefix) &&
      !contains_slash(slice_between(name, prefix.length(), name.length())) &&
      !compiler_class(name) {
      out.push(name)
    }
    i = i + 1
  }
  out
}

///|
/// Anonymous, local and lambda classes (`Foo$1`, Kotlin's
/// `Transformations$switchMap$2`) and Kotlin's `$DefaultImpls` /
/// `$WhenMappings` helpers: not API, whatever their access flags say.
fn compiler_class(binary : String) -> Bool {
  let keep_lower = starts_with(binary, "android/R$") ||
    starts_with(binary, "android/Manifest$")
  let simple = match binary.rev_find("/") {
    Some(cut) => slice_between(binary, cut + 1, binary.length())
    None => binary
  }
  let parts = simple.split("$").collect()
  for k, part in parts {
    if k == 0 {
      continue
    }
    let seg = part.to_owned()
    if seg == "" || seg == "DefaultImpls" || seg == "WhenMappings" {
      return true
    }
    let c = seg[0]
    if (c >= '0' && c <= '9') || (!keep_lower && c >= 'a' && c <= 'z') {
      return true
    }
  }
  false
}

///|
fn contains_slash(text : String) -> Bool {
  text.contains("/")
}

///|
fn collect_pkg_refs(
  index : ClassIndex,
  api : ApiDb,
  config : TransConfig,
  pkg_name : String,
  refs : Array[String],
) -> Unit {
  match tier_pkg(pkg_name) {
    None => ()
    Some(pkg) => {
      let names = classes_in(index, pkg)
      let mut i = 0
      while i < names.length() {
        match index.load(names[i]) {
          None => ()
          Some(file) => {
            push_type(file.super_class, refs)
            let mut j = 0
            while j < file.interfaces.length() {
              push_type(file.interfaces[j], refs)
              j = j + 1
            }
            j = 0
            while j < file.methods.length() {
              scan_desc(file.methods[j].descriptor, refs)
              j = j + 1
            }
            j = 0
            while j < file.fields.length() {
              scan_desc(file.fields[j].descriptor, refs)
              j = j + 1
            }
          }
        }
        i = i + 1
      }
      ignore(api)
      ignore(config)
    }
  }
}

///|
fn scan_desc(desc : String, refs : Array[String]) -> Unit {
  let chars = desc.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == 'L' {
      let buf = StringBuilder()
      i = i + 1
      while i < chars.length() && chars[i] != ';' {
        buf.write_char(chars[i])
        i = i + 1
      }
      push_type(buf.to_string(), refs)
    }
    i = i + 1
  }
}

///|
fn push_type(binary : String, refs : Array[String]) -> Unit {
  if binary == "" || binary == "java/lang/Object" {
    return
  }
  if !list_has(refs, binary) {
    refs.push(binary)
  }
}

///|
fn note_imports(
  src : String,
  imports : Array[String],
  self_alias : String,
) -> Unit {
  let chars = src.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      while i < chars.length() && chars[i] != '\n' {
        i = i + 1
      }
    } else if chars[i] == '@' {
      let buf = StringBuilder()
      i = i + 1
      while i < chars.length() && is_ident_char(chars[i]) {
        buf.write_char(chars[i])
        i = i + 1
      }
      let name = buf.to_string()
      // Generated packages are PascalCase; `@debug` (core) is added by write_moon_pkg.
      if name != "" &&
        name[0] >= 'A' &&
        name[0] <= 'Z' &&
        name != self_alias &&
        name != "JniRuntime" &&
        !list_has(imports, name) {
        imports.push(name)
      }
    } else {
      i = i + 1
    }
  }
}

///|
fn note_hand_imports(
  src : String,
  imports : Array[String],
  self_alias : String,
) -> Unit {
  let chars = src.to_array()
  let mut i = 0
  while i < chars.length() {
    let ch = chars[i]
    if ch == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      i = i + 2
      while i < chars.length() && chars[i] != '\n' {
        i = i + 1
      }
    } else if ch == '"' {
      i = i + 1
      while i < chars.length() && chars[i] != '"' {
        if chars[i] == '\\' && i + 1 < chars.length() {
          i = i + 2
        } else {
          i = i + 1
        }
      }
      if i < chars.length() {
        i = i + 1
      }
    } else if ch == '\'' {
      i = i + 1
      while i < chars.length() && chars[i] != '\'' {
        if chars[i] == '\\' && i + 1 < chars.length() {
          i = i + 2
        } else {
          i = i + 1
        }
      }
      if i < chars.length() {
        i = i + 1
      }
    } else if ch == '@' {
      let buf = StringBuilder()
      i = i + 1
      while i < chars.length() && is_ident_char(chars[i]) {
        buf.write_char(chars[i])
        i = i + 1
      }
      let name = buf.to_string()
      if i < chars.length() &&
        chars[i] == '.' &&
        name != "" &&
        name[0] >= 'A' &&
        name[0] <= 'Z' &&
        name != self_alias &&
        name != "JniRuntime" &&
        !list_has(imports, name) {
        imports.push(name)
      }
    } else {
      i = i + 1
    }
  }
}

///|
fn merge_imports(pkg_name : String, imports : Array[String]) -> Array[String] {
  let out = imports.copy()
  let old = text_of(jni_read_file(pkg_name + "/moon.pkg"))
  let main = match old.find("}") {
    Some(cut) => slice_between(old, 0, cut)
    None => old
  }
  for line in split_lines(main) {
    let t = trim(line)
    if t.has_prefix("\"opraying/jni/") {
      let name = slice_between(t, 14, t.length())
      let bare = match name.find("\"") {
        Some(q) => slice_between(name, 0, q)
        None => name
      }
      if bare != pkg_name && !out.contains(bare) {
        out.push(bare)
      }
    }
  }
  out
}

///|
/// The `import { ... } for "test"` entries of `pkg_name/moon.pkg`.
fn old_test_imports(pkg_name : String) -> Array[String] {
  let old = text_of(jni_read_file(pkg_name + "/moon.pkg"))
  let out : Array[String] = []
  let end = match old.find("} for \"test\"") {
    Some(cut) => cut
    None => return out
  }
  let head = slice_between(old, 0, end)
  let start = match head.rev_find("import {") {
    Some(at) => at
    None => return out
  }
  for line in split_lines(slice_between(head, start, end)) {
    let t = trim(line)
    if t.has_prefix("\"") {
      let inner = slice_between(t, 1, t.length())
      match inner.find("\"") {
        Some(q) => out.push(slice_between(inner, 0, q))
        None => ()
      }
    }
  }
  out
}

///|
/// Extra non-`opraying/jni/` main `import { ... }` entries in `pkg_name/moon.pkg`.
fn old_extra_imports(pkg_name : String) -> Array[String] {
  let old = text_of(jni_read_file(pkg_name + "/moon.pkg"))
  let out : Array[String] = []
  let main = match old.find("}") {
    Some(cut) => slice_between(old, 0, cut)
    None => return out
  }
  for line in split_lines(main) {
    let t = trim(line)
    if t.has_prefix("\"") &&
      !t.has_prefix("\"opraying/jni/") &&
      !t.has_prefix("\"moonbitlang/core/debug\"") {
      let inner = slice_between(t, 1, t.length())
      match inner.find("\"") {
        Some(q) => {
          let pkg = slice_between(inner, 0, q)
          if !out.contains(pkg) {
            out.push(pkg)
          }
        }
        None => ()
      }
    }
  }
  out
}

///|
fn write_moon_pkg(pkg_name : String, imports : Array[String]) -> Unit {
  let buf = StringBuilder()
  buf.write_string("import {\n")
  // JniRuntime first, the rest sorted: discovery order varies with sharding.
  let sorted = imports.filter(name => name != "JniRuntime")
  let extra = old_extra_imports(pkg_name)
  let old_pkg_text = text_of(jni_read_file(pkg_name + "/moon.pkg"))
  let mut allow_exp = old_pkg_text.contains("allow-experimental-packages")
  for fname in split_lines(jni_list_hand_mbt(pkg_name)) {
    let trimmed = trim(fname)
    if trimmed != "" {
      let bytes = jni_read_file(pkg_name + "/" + trimmed)
      if bytes.length() > 0 {
        let hand_text = text_of(bytes)
        note_hand_imports(hand_text, sorted, pkg_name)
        if hand_text.contains("@io.") &&
          !extra.contains("moonbitlang/core/async/io") {
          extra.push("moonbitlang/core/async/io")
        }
      }
    }
  }
  if extra.contains("moonbitlang/core/async/io") {
    allow_exp = true
  }
  sorted.sort_by((a, b) => str_cmp(a, b))
  if imports.contains("JniRuntime") {
    sorted.insert(0, "JniRuntime")
  }
  let mut i = 0
  while i < sorted.length() {
    buf.write_string("  \"opraying/jni/" + sorted[i] + "\",\n")
    i = i + 1
  }
  // `@debug.Debug` on every wrapper (a Java class may itself be named `Debug`).
  buf.write_string("  \"moonbitlang/core/debug\",\n")
  for ext in extra {
    buf.write_string("  \"" + ext + "\",\n")
  }
  buf.write_string("}\n\n")
  // Test imports: JniHarness for the device tests, plus whatever the shell's
  // moon.pkg already lists (a test that drives a package above this one).
  let tests = old_test_imports(pkg_name)
  if jni_read_file(pkg_name + "/smoke_device_test.mbt").length() > 0 &&
    !tests.contains("opraying/jni/JniHarness") {
    tests.insert(0, "opraying/jni/JniHarness")
  }
  if tests.length() > 0 {
    buf.write_string("import {\n")
    for t in tests {
      buf.write_string("  \"" + t + "\",\n")
    }
    buf.write_string("} for \"test\"\n\n")
  }
  buf.write_string("supported_targets = \"native\"\n\n")
  // Generic wrappers carry their Java type parameters as phantoms.
  buf.write_string("warnings = \"-unused_type_variable\"\n")
  if allow_exp {
    buf.write_string(
      "\noptions(\n  \"allow-experimental-packages\": true,\n)\n",
    )
  }
  write_text(pkg_name + "/moon.pkg", buf.to_string())
}

///|
fn cached_params(
  index : ClassIndex,
  root : String,
  aliases : Array[String],
  jobs : Int32,
) -> ParamIndex {
  let fp = jni_sources_fp(root)
  let path = "generated/.param-cache"
  match load_param_cache(path, fp) {
    Some(cached) => {
      println("profile params cache hit")
      cached
    }
    None => {
      let t0 = jni_now_ms()
      let scanned = if jobs > 1 && aliases.length() > 1 {
        scan_params_parallel(index, root, aliases, jobs, fp)
      } else {
        params_for(index, root, aliases)
      }
      save_param_cache(path, fp, scanned)
      println("profile params scan " + (jni_now_ms() - t0).to_string())
      println("profile params cache miss")
      scanned
    }
  }
}

///|
fn scan_params_parallel(
  index : ClassIndex,
  root : String,
  aliases : Array[String],
  jobs : Int32,
  fp : String,
) -> ParamIndex {
  let mut next = 0
  let mut live : Array[Int32] = []
  let mut failed = false
  while (!failed && next < aliases.length()) || live.length() > 0 {
    while next < aliases.length() && live.length() < jobs && !failed {
      let pid = jni_fork()
      if pid == 0 {
        let one : Array[String] = [aliases[next]]
        let part = params_for(index, root, one)
        save_param_cache("generated/.param-part-" + aliases[next], fp, part)
        jni_exit_now(0)
      } else if pid > 0 {
        live.push(pid)
        next = next + 1
      } else {
        let one : Array[String] = [aliases[next]]
        let part = params_for(index, root, one)
        save_param_cache("generated/.param-part-" + aliases[next], fp, part)
        next = next + 1
      }
    }
    if live.length() > 0 {
      if jni_waitpid(live[0]) != 0 {
        failed = true
      }
      let rest : Array[Int32] = []
      let mut k = 1
      while k < live.length() {
        rest.push(live[k])
        k = k + 1
      }
      live = rest
    }
  }
  let merged = ParamIndex::empty()
  let mut i = 0
  while i < aliases.length() {
    match load_param_cache("generated/.param-part-" + aliases[i], fp) {
      None => ()
      Some(part) => merge_params(merged, part)
    }
    i = i + 1
  }
  merged
}

///|
fn merge_params(into : ParamIndex, part : ParamIndex) -> Unit {
  let rows = part.rows()
  let mut i = 0
  while i < rows.length() {
    into.insert(rows[i].0, rows[i].1)
    i = i + 1
  }
  let nulls = part.null_rows()
  i = 0
  while i < nulls.length() {
    into.insert_null(nulls[i].0, nulls[i].1)
    i = i + 1
  }
  let docs = part.doc_rows()
  i = 0
  while i < docs.length() {
    into.insert_doc(docs[i].0, docs[i].1)
    i = i + 1
  }
  let cdocs = part.class_doc_rows()
  i = 0
  while i < cdocs.length() {
    into.insert_class_doc(cdocs[i].0, cdocs[i].1)
    i = i + 1
  }
}

///|
fn save_param_cache(path : String, fp : String, params : ParamIndex) -> Unit {
  let buf = StringBuilder()
  buf.write_string(fp + "\tv7\n")
  let rows = params.rows()
  let mut i = 0
  while i < rows.length() {
    let key = rows[i].0
    let names = rows[i].1
    buf.write_string(tabs_of(key))
    let mut j = 0
    while j < names.length() {
      buf.write_string("\t" + names[j])
      j = j + 1
    }
    buf.write_string("\n")
    i = i + 1
  }
  buf.write_string("---\n")
  let null_rows = params.null_rows()
  i = 0
  while i < null_rows.length() {
    buf.write_string(tabs_of(null_rows[i].0))
    let mut j = 0
    while j < null_rows[i].1.length() {
      buf.write_string("\t" + null_rows[i].1[j].to_string())
      j = j + 1
    }
    buf.write_string("\n")
    i = i + 1
  }
  buf.write_string("---docs---\n")
  let doc_rows = params.doc_rows()
  i = 0
  while i < doc_rows.length() {
    buf.write_string(
      tabs_of(doc_rows[i].0) + "\t" + sanitize_cache_val(doc_rows[i].1) + "\n",
    )
    i = i + 1
  }
  buf.write_string("---cdocs---\n")
  let cdoc_rows = params.class_doc_rows()
  i = 0
  while i < cdoc_rows.length() {
    buf.write_string(
      cdoc_rows[i].0 + "\t" + sanitize_cache_val(cdoc_rows[i].1) + "\n",
    )
    i = i + 1
  }
  mkdir_p("generated")
  write_text(path, buf.to_string())
}

///|
fn sanitize_cache_val(text : String) -> String {
  let chars = text.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '\t' || c == '\n' || c == '\r' {
      buf.write_char(' ')
    } else {
      buf.write_char(c)
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn load_param_cache(path : String, fp : String) -> ParamIndex? {
  let text = text_of(jni_read_file(path))
  if text.length() == 0 {
    return None
  }
  let lines = split_lines(text)
  if lines.length() == 0 || lines[0] != fp + "\tv7" {
    return None
  }
  let params = ParamIndex::empty()
  let mut i = 1
  let mut section = 0
  while i < lines.length() {
    if lines[i] == "---" {
      section = 1
    } else if lines[i] == "---docs---" {
      section = 2
    } else if lines[i] == "---cdocs---" {
      section = 3
    } else if lines[i].length() > 0 {
      let fields = split_tabs(lines[i])
      if section == 3 {
        if fields.length() >= 2 {
          params.insert_class_doc(fields[0], fields[1])
        }
      } else if fields.length() >= 3 {
        let key = fields[0] + "\n" + fields[1] + "\n" + fields[2]
        if section == 1 {
          let kinds : Array[Int32] = []
          let mut j = 3
          while j < fields.length() {
            kinds.push(parse_toml_int(fields[j], 0))
            j = j + 1
          }
          params.insert_null(key, kinds)
        } else if section == 2 {
          if fields.length() >= 4 {
            params.insert_doc(key, fields[3])
          }
        } else {
          let names : Array[String] = []
          let mut j = 3
          while j < fields.length() {
            names.push(fields[j])
            j = j + 1
          }
          params.insert(key, names)
        }
      }
    }
    i = i + 1
  }
  Some(params)
}

///|
fn tabs_of(key : String) -> String {
  let chars = key.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\n' {
      buf.write_char('\t')
    } else {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn split_tabs(line : String) -> Array[String] {
  let chars = line.to_array()
  let out : Array[String] = []
  let mut buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\t' {
      out.push(buf.to_string())
      buf = StringBuilder()
    } else {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  out.push(buf.to_string())
  out
}

///|
fn params_for(
  index : ClassIndex,
  root : String,
  aliases : Array[String],
) -> ParamIndex {
  let params = ParamIndex::empty()
  let seen = @hashmap.HashMap::HashMap([])
  let mut i = 0
  while i < aliases.length() {
    match tier_pkg(aliases[i]) {
      None => ()
      Some(pkg) => {
        let names = classes_in(index, pkg)
        let mut j = 0
        while j < names.length() {
          let outer = cut_dollar(names[j])
          if !seen.contains(outer) {
            seen.set(outer, 1)
            let path = root + "/" + outer + ".java"
            let bytes = jni_read_file(path)
            if bytes.length() > 0 {
              params.add_source(outer, text_of(bytes))
            }
          }
          j = j + 1
        }
      }
    }
    i = i + 1
  }
  params
}

///|
fn cut_dollar(binary : String) -> String {
  let chars = binary.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() && chars[i] != '$' {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn mkdir_p(path : String) -> Unit {
  let chars = path.to_array()
  let buf = StringBuilder()
  let mut n = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '/' && n > 0 {
      ignore(jni_mkdir(buf.to_string()))
    }
    buf.write_char(chars[i])
    n = n + 1
    i = i + 1
  }
  ignore(jni_mkdir(path))
}

///|
fn write_text(path : String, text : String) -> Unit {
  jni_write_text(path, text)
}

///|
fn text_of(bytes : Bytes) -> String {
  let buf = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let n = bytes[i].to_int()
    if n < 128 {
      match n.to_char() {
        Some(c) => buf.write_char(c)
        None => ()
      }
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn join_args(req : GenRequest) -> String {
  let buf = StringBuilder()
  buf.write_string(if req.with_deps { "deps" } else { "nodeps" })
  buf.write_string(if req.merge_scc { " merge" } else { " split" })
  buf.write_string(" j=" + req.jobs.to_string())
  if req.jar_path != "" {
    buf.write_string(" jar=" + req.jar_path)
  }
  if req.jar_list != "" {
    buf.write_string(" jar-list=" + req.jar_list)
  }
  let mut i = 0
  while i < req.packages.length() {
    buf.write_string(" " + req.packages[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn config_key(config : TransConfig) -> String {
  let buf = StringBuilder()
  buf.write_string(config.min_sdk.to_string())
  let mut i = 0
  while i < config.layers.length() {
    buf.write_string(" " + config.layers[i])
    i = i + 1
  }
  let append_map = fn(
    tag : String,
    tbl : @hashmap.HashMap[String, Array[String]],
  ) {
    let entries : Array[String] = []
    for name, extra in tbl {
      entries.push(tag + ":" + name + "=" + extra.join(","))
    }
    entries.sort()
    for entry in entries {
      buf.write_string(" " + entry)
    }
  }
  append_map("sub", config.subclass)
  append_map("man", config.subclass_manual)
  append_map("iface", config.subclass_interfaces)
  append_map("meth", config.subclass_methods)
  buf.to_string()
}

///|
fn load_repo_config() -> TransConfig {
  let bytes = jni_read_file("JniTools/translation-config.toml")
  if bytes.length() == 0 {
    TransConfig::empty()
  } else {
    TransConfig::parse(text_of(bytes))
  }
}

///|
fn android_jar_path() -> String {
  let direct = jni_getenv("ANDROID_JAR")
  if direct != "" {
    return direct
  }
  let home = jni_getenv("ANDROID_HOME")
  if home != "" {
    home + "/platforms/android-35/android.jar"
  } else {
    "/opt/homebrew/share/android-commandlinetools/platforms/android-35/android.jar"
  }
}

///|
fn sdk_api_xml() -> String {
  let home = jni_getenv("ANDROID_HOME")
  if home != "" {
    home + "/platforms/android-35/data/api-versions.xml"
  } else {
    "/opt/homebrew/share/android-commandlinetools/platforms/android-35/data/api-versions.xml"
  }
}

///|
fn sources_root() -> String {
  let home = jni_getenv("ANDROID_HOME")
  if home != "" {
    home + "/sources/android-35"
  } else {
    "/opt/homebrew/share/android-commandlinetools/sources/android-35"
  }
}

///|
