///|
/// port-status: smoke
test "array list stores an object" {
  if !@JniHarness.on_device() {
    return
  }
  let list = @JavaUtil.ArrayList::new()
  match @JavaLang.Object::from_string("m") {
    None => assert_true(false)
    Some(item) => {
      list.add_last(item)
      assert_eq(list.size(), 1)
    }
  }
}
