///|
/// Creates a `Path` from a filesystem path string using `Paths.get(path, ...)`.
pub fn Path::from_string(path : String) -> Path raise @JniRuntime.JniError {
  let empty : @JniRuntime.JObjectArray[@JavaLang.JString] = match
    @JniRuntime.JObjectArray::make(0) {
    Some(arr) => arr
    None => raise @JniRuntime.JniError::Missing
  }
  Paths::get_string_array_string(path, empty)
}
