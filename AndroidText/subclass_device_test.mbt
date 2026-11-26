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
impl @AndroidText.TextWatcherImpl for Recorder with fn before_text_changed(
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
impl @AndroidText.TextWatcherImpl for Recorder with fn on_text_changed(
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
impl @AndroidText.TextWatcherImpl for Recorder with fn after_text_changed(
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
  let rec = Recorder::{ calls: [], }
  let watcher = @AndroidText.TextWatcher::from_impl(rec)
  // Java dispatches through the interface: TextWatcher.onTextChanged -> stub.
  watcher.before_text_changed("abc", 0, 1, 2)
  watcher.on_text_changed("abd", 2, 1, 1)
  watcher.after_text_changed(
    @AndroidText.SpannableStringBuilder::new_char_sequence("abd"),
  )
  assert_eq(rec.calls, ["before abc 0 1 2", "on abd 2 1 1", "after abd"])
}

///|
/// port-status: subclass
test "Editable notifies a MoonBit TextWatcher" {
  if !@JniHarness.on_device() {
    return
  }
  let rec = Recorder::{ calls: [], }
  let text = @AndroidText.SpannableStringBuilder::new_char_sequence("ab")
  text.set_span(@AndroidText.TextWatcher::from_impl(rec), 0, 2, 18)
  ignore(text.append("c"))
  assert_eq(rec.calls, ["before ab 2 0 1", "on abc 2 0 1", "after abc"])
}

///|
fn drop_watcher() -> Unit raise {
  ignore(@AndroidText.TextWatcher::from_impl(Recorder::{ calls: [], }))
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

///|
/// `new mbt.sub.android.text.TextWatcher()`: the constructor Java code uses,
/// which takes its MoonBit side from the registered factory.
let m_watcher_java_new : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"mbt/sub/android/text/TextWatcher", b"<init>", b"()V", false,
)

///|
fn java_made_watcher() -> @AndroidText.TextWatcher raise {
  let obj = m_watcher_java_new.invoke_new(@JniRuntime.Args::make(0))
  @JniRuntime.check_jni()
  match obj {
    Some(o) => @AndroidText.TextWatcher::from_jobject(o)
    None => raise @JniRuntime.JniError::Missing
  }
}

///|
/// Creates one watcher through the factory and drops it.
fn poke_java_made(text : String) -> Unit raise {
  java_made_watcher().on_text_changed(text, 0, 0, 0)
}

///|
fn settle_handlers(limit : Int32) -> Int32 {
  let mut spins = 0
  while spins < 40 {
    @JniHarness.java_gc()
    if @JniRuntime.handler_count() <= limit {
      break
    }
    @JniHarness.sleep_ms(100)
    spins = spins + 1
  }
  @JniRuntime.handler_count()
}

///|
/// port-status: subclass
test "one MoonBit factory per stub: a second register raises, replace swaps" {
  if !@JniHarness.on_device() {
    return
  }
  let made : Array[String] = []
  let rec = Recorder::{ calls: [], }
  @JniHarness.java_gc()
  let base = settle_handlers(@JniRuntime.handler_count())
  @AndroidText.TextWatcher::register_impl_factory(_ => {
    made.push("first")
    (rec : &@AndroidText.TextWatcherImpl)
  })
  assert_eq(@JniRuntime.handler_count(), base + 1)
  let text = try
    @AndroidText.TextWatcher::register_impl_factory(_ => {
      made.push("second")
      (rec : &@AndroidText.TextWatcherImpl)
    })
  catch {
    e => e.to_string()
  } noraise {
    _ => "no error"
  }
  assert_true(
    text.contains("IllegalStateException") &&
    text.contains("already registered"),
    msg=text,
  )
  // The rejected factory's handle is released; the first one stays.
  assert_eq(@JniRuntime.handler_count(), base + 1)
  poke_java_made("a")
  @AndroidText.TextWatcher::replace_impl_factory(_ => {
    made.push("third")
    (rec : &@AndroidText.TextWatcherImpl)
  })
  poke_java_made("b")
  assert_eq(made, ["first", "third"])
  assert_eq(rec.calls, ["on a 0 0 0", "on b 0 0 0"])
  // Instances are collected; the factory (one handle) stays registered.
  let left = settle_handlers(base + 1)
  assert_eq(left, base + 1)
}

///|
/// port-status: subclass
test "replacing a factory from inside it defers the release to the running call" {
  if !@JniHarness.on_device() {
    return
  }
  let made : Array[String] = []
  let rec = Recorder::{ calls: [], }
  // The previous test (same process) may have left a factory registered.
  @AndroidText.TextWatcher::replace_impl_factory(_ => {
    (rec : &@AndroidText.TextWatcherImpl)
  })
  let base = settle_handlers(@JniRuntime.handler_count())
  @AndroidText.TextWatcher::replace_impl_factory(_ => {
    made.push("outer")
    // Retires this very factory while MbtHandler.adopt runs it.
    @AndroidText.TextWatcher::replace_impl_factory(_ => {
      made.push("inner")
      (rec : &@AndroidText.TextWatcherImpl)
    })
    made.push("outer-after-replace")
    (rec : &@AndroidText.TextWatcherImpl)
  })
  for i in 0..<200 {
    poke_java_made("x\{i % 2}")
  }
  // The first instance ran the outer factory; the other 199 the inner one.
  assert_eq(made.length(), 201)
  assert_eq([made[0], made[1], made[2]], [
    "outer", "outer-after-replace", "inner",
  ])
  assert_eq(rec.calls.length(), 200)
  let left = settle_handlers(base)
  assert_eq(left, base)
}
