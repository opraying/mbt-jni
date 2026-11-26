///|
/// `parents` is the exception and its superclasses (`java/lang/...` form).
/// Checked only when none of them is `RuntimeException` or `Error`.
/// `NumberFormatException` is unchecked even if a class file lists it in
/// `throws`. `IOException` is checked.
pub fn is_checked_exception(parents : Array[String]) -> Bool {
  let mut i = 0
  while i < parents.length() {
    let name = parents[i]
    if name == "java/lang/RuntimeException" || name == "java/lang/Error" {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Keep only checked exception names. The jar reader passes each declared
/// throw together with its superclasses.
pub fn checked_throws(
  declared : Array[(String, Array[String])],
) -> Array[String] {
  let out = []
  let mut i = 0
  while i < declared.length() {
    let (name, parents) = declared[i]
    if is_checked_exception(parents) {
      out.push(name)
    }
    i = i + 1
  }
  out
}
