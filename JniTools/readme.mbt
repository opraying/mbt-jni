///|
extern "C" fn jni_list_generated_mbt() -> String = "jni_list_generated_mbt"

///|
/// Human introduction for one generated Java / Android package.
pub fn package_readme(name : String, java_pkg : String) -> String {
  let body = if java_pkg == "com.google.android.gms.internal.play_billing" {
    "MoonBit bindings to `\{java_pkg}`."
  } else {
    let url = "https://developer.android.com/reference/" +
      dots_to_slashes(java_pkg) +
      "/package-summary"
    "MoonBit bindings to [\{java_pkg}](\{url})."
  }
  "# \{name}\n\n\{body}\n\nPart of [jni](../README.md).\n"
}

///|
/// `/// java: android.widget.TextView` → `android.widget`.
pub fn java_package_of(text : String) -> String {
  for line in text.split("\n") {
    if line.has_prefix("/// java: ") {
      let cls = line[10:].trim().to_owned()
      match cls.rev_find(".") {
        Some(i) => return cls[:i].to_owned()
        None => return cls
      }
    }
  }
  ""
}

///|
fn write_package_readme(pkg : String, java_pkg : String) -> Unit {
  write_text(pkg + "/README.md", package_readme(pkg, java_pkg))
}

///|
/// Refresh a README for every package directory that already has a generated stub.
pub fn write_sdk_readmes() -> Int32 {
  let mut n = 0
  let listed = jni_list_generated_mbt()
  for raw in listed.split("\n") {
    let path = raw.to_owned()
    if path == "" {
      continue
    }
    let java = java_package_of(text_of(jni_read_file(path)))
    if java == "" {
      continue
    }
    let pkg = match path.split_once("/") {
      Some((name, _)) => name.to_owned()
      None => path
    }
    write_package_readme(pkg, java)
    n = n + 1
  }
  n
}
