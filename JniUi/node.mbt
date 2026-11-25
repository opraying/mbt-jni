///|
/// - **Overlay**: builder-values

///|
/// One widget in a declarative tree. No JNI.
pub struct Node {
  key : String
  tag : Int
  text : String
  kids : Array[Node]
  on_click : (() -> Unit)?
  on_change : ((String) -> Unit)?
  count : Int
  key_fn : ((Int) -> String)?
  row_fn : ((Int) -> Node)?
  color : Int
}

///|
/// Column. Empty `key` means "position among siblings".
pub fn column(key : String, kids : ArrayView[Node]) -> Node {
  box(1, key, "", kids.to_owned(), None, None, 0, None, None, 0)
}

///|
/// Horizontal `LinearLayout`.
pub fn row(key : String, kids : ArrayView[Node]) -> Node {
  box(2, key, "", kids.to_owned(), None, None, 0, None, None, 0)
}

///|
/// A `TextView`.
pub fn text(content : String, key~ : String = "") -> Node {
  box(3, key, content, [], None, None, 0, None, None, 0)
}

///|
/// A `Button`. `on_click` runs on the UI thread.
pub fn button(label : String, on_click : () -> Unit, key~ : String = "") -> Node {
  box(4, key, label, [], Some(on_click), None, 0, None, None, 0)
}

///|
/// An `EditText`. `on_change` gets the whole text after each edit.
pub fn edit(
  value : String,
  on_change : (String) -> Unit,
  key~ : String = "",
) -> Node {
  box(5, key, value, [], None, Some(on_change), 0, None, None, 0)
}

///|
/// Virtualized `ListView`. `row` is called for the rows on screen, not for every index.
pub fn list(
  count : Int,
  key : (Int) -> String,
  row : (Int) -> Node,
  key_name~ : String = "",
) -> Node {
  box(6, key_name, "", [], None, None, count, Some(key), Some(row), 0)
}

///|
/// Vertical space, `height_dp` dp high.
pub fn spacer(height_dp : Int, key~ : String = "") -> Node {
  box(7, key, "", [], None, None, height_dp, None, None, 0)
}

///|
/// A colored `ImageView`. There is no bitmap decoder here; the color is the placeholder.
pub fn image(argb : Int, key~ : String = "") -> Node {
  box(8, key, "", [], None, None, 0, None, None, argb)
}

///|
fn box(
  tag : Int,
  key : String,
  text : String,
  kids : Array[Node],
  on_click : (() -> Unit)?,
  on_change : ((String) -> Unit)?,
  count : Int,
  key_fn : ((Int) -> String)?,
  row_fn : ((Int) -> Node)?,
  color : Int,
) -> Node {
  {
    key,
    tag,
    text,
    kids,
    on_click,
    on_change,
    count,
    key_fn,
    row_fn,
    color,
  }
}

///|
/// Sibling identity. An empty key is the tag plus the index, so inserts shift later siblings.
pub fn node_key(node : Node, index : Int) -> String {
  if node.key == "" {
    node.tag.to_string() + "#" + index.to_string()
  } else {
    node.key
  }
}
