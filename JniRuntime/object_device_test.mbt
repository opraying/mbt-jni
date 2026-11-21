///|
struct StrWrap {
  obj : @JniRuntime.JObject
}

///|
impl @JniRuntime.JavaObject for StrWrap with as_jobject(self) {
  self.obj
}

///|
impl @JniRuntime.JavaObject for StrWrap with from_jobject(obj) {
  { obj, }
}

///|
impl @JniRuntime.JavaObject for StrWrap with static_class_name() {
  Some(b"java/lang/String")
}

///|
struct ViewWrap {
  obj : @JniRuntime.JObject
}

///|
impl @JniRuntime.JavaObject for ViewWrap with as_jobject(self) {
  self.obj
}

///|
impl @JniRuntime.JavaObject for ViewWrap with from_jobject(obj) {
  { obj, }
}

///|
impl @JniRuntime.JavaObject for ViewWrap with static_class_name() {
  Some(b"android/view/View")
}

///|
test "java object identity hash show and cast" {
  if !@JniHarness.on_device() {
    return
  }
  match @JniRuntime.jstring("hello") {
    None => assert_true(false)
    Some(text) =>
      match @JniRuntime.jstring("hello") {
        None => assert_true(false)
        Some(other) => {
          assert_true(text == text)
          assert_true(!(text == other))
          assert_true(text.hash() == text.hash())
          assert_true(text.to_string() == "hello")
          let wrapped : StrWrap? = @JniRuntime.cast(text)
          match wrapped {
            None => assert_true(false)
            Some(_) => assert_true(true)
          }
          let view : ViewWrap? = @JniRuntime.cast(text)
          assert_true(view is None)
          let _hold = (text, other)
          ignore(_hold)
        }
      }
  }
}
