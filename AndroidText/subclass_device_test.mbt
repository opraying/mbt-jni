///|
/// A MoonBit `TextWatcher` (generated stub `mbt.sub.android.text.TextWatcher`).
priv struct Recorder {
  calls : Array[String]
}

///|
fn text_of(s : @JavaLang.CharSequence?) -> String {
  match s {
    Some(chars) => chars.to_string_()
    None => "null"
  }
}

///|
impl @AndroidText.TextWatcherImpl for Recorder with before_text_changed(
  self,
  _host,
  s,
  start,
  count,
  after,
) {
  self.calls.push("before \{text_of(s)} \{start} \{count} \{after}")
}

///|
impl @AndroidText.TextWatcherImpl for Recorder with on_text_changed(
  self,
  _host,
  s,
  start,
  before,
  count,
) {
  self.calls.push("on \{text_of(s)} \{start} \{before} \{count}")
}

///|
impl @AndroidText.TextWatcherImpl for Recorder with after_text_changed(
  self,
  _host,
  s,
) {
  let text = match s {
    Some(editable) => editable.to_string_()
    None => "null"
  }
  self.calls.push("after \{text}")
}

///|
/// port-status: subclass
test "MoonBit TextWatcher receives Java interface calls" {
  if !@JniHarness.on_device() {
    return
  }
  let rec = Recorder::{ calls: [] }
  let watcher = @AndroidText.TextWatcher::from_impl(rec)
  // Java dispatches through the interface: TextWatcher.onTextChanged -> stub.
  watcher.before_text_changed("abc", 0, 1, 2)
  watcher.on_text_changed("abd", 2, 1, 1)
  watcher.after_text_changed(@AndroidText.SpannableStringBuilder::new_char_sequence("abd"))
  assert_eq(rec.calls, ["before abc 0 1 2", "on abd 2 1 1", "after abd"])
}

///|
/// port-status: subclass
test "Editable notifies a MoonBit TextWatcher" {
  if !@JniHarness.on_device() {
    return
  }
  let rec = Recorder::{ calls: [] }
  let text = @AndroidText.SpannableStringBuilder::new_char_sequence("ab")
  text.set_span(@AndroidText.TextWatcher::from_impl(rec), 0, 2, 18)
  ignore(text.append("c"))
  assert_eq(rec.calls, ["before ab 2 0 1", "on abc 2 0 1", "after abc"])
}

///|
fn drop_watcher() -> Unit raise {
  ignore(@AndroidText.TextWatcher::from_impl(Recorder::{ calls: [] }))
}

///|
/// port-status: subclass
test "collected MoonBit TextWatchers release their handlers" {
  if !@JniHarness.on_device() {
    return
  }
  drop_watcher()
  @JniHarness.java_gc()
  @JniHarness.sleep_ms(200)
  let base_handlers = @JniRuntime.handler_count()
  let base_globals = @JniRuntime.live_globals()
  for _ in 0..<5000 {
    drop_watcher()
  }
  let mut spins = 0
  while spins < 40 {
    @JniHarness.java_gc()
    if @JniRuntime.handler_count() <= base_handlers &&
      @JniRuntime.live_globals() <= base_globals {
      break
    }
    @JniHarness.sleep_ms(100)
    spins = spins + 1
  }
  let handlers = @JniRuntime.handler_count()
  let globals = @JniRuntime.live_globals()
  assert_true(
    handlers <= base_handlers && globals <= base_globals,
    msg="handlers \{handlers} (base \{base_handlers}), globals \{globals} (base \{base_globals})",
  )
}