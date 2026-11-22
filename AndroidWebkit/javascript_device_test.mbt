///|
priv struct JsBridge {
  messages : Array[String?]
}

///|
impl @JavaLang.ObjectImpl for JsBridge with post_message(self, _host, msg) {
  self.messages.push(msg)
}

///|
priv struct TestWebClient {
  super_override : Ref[Bool]
}

///|
impl @AndroidWebkit.WebViewClientImpl for TestWebClient with should_override_url_loading(
  self,
  host,
  view,
  url,
) {
  self.super_override.val = host.super_should_override_url_loading(view, url)
  true
}

///|
test "Object stub carries @JavascriptInterface annotation and WebView interop works" {
  if !@JniHarness.on_device() {
    return
  }
  let bridge = JsBridge::{ messages: [] }
  let host_obj = @JavaLang.Object::from_impl(bridge)
  // Verify via Java reflection that postMessage(String) has @JavascriptInterface
  let cls = @JniRuntime.get_object_class(host_obj.as_jobject()).unwrap()
  let str_cls = @JniRuntime.cached_class(b"java/lang/String").unwrap()
  let js_ann_cls = @JniRuntime.cached_class(b"android/webkit/JavascriptInterface").unwrap()
  let get_method = @JniRuntime.MemberCell::make(
    b"java/lang/Class",
    b"getMethod",
    b"(Ljava/lang/String;[Ljava/lang/Class;)Ljava/lang/reflect/Method;",
    false,
  )
  let cls_arr = @JniRuntime.new_object_array(
    @JniRuntime.cached_class(b"java/lang/Class").unwrap(),
    1,
    Some(str_cls),
  ).unwrap()
  let ga = get_method.borrow_args(2)
  ga.set_string(0, "postMessage")
  ga.set_obj(1, cls_arr)
  let refl_m = get_method.invoke_obj(cls, ga).unwrap()
  @JniRuntime.keepalive(cls_arr)
  ga.drop_locals()
  get_method.release_args()
  @JniRuntime.check_jni()
  let is_ann = @JniRuntime.MemberCell::make(
    b"java/lang/reflect/Method",
    b"isAnnotationPresent",
    b"(Ljava/lang/Class;)Z",
    false,
  )
  let ia = is_ann.borrow_args(1)
  ia.set_obj(0, js_ann_cls)
  assert_true(is_ann.invoke_bool(refl_m, ia))
  @JniRuntime.keepalive(js_ann_cls)
  is_ann.release_args()
  // Call postMessage directly from JNI
  let post_m = @JniRuntime.MemberCell::make(
    b"mbt/sub/java/lang/Object",
    b"postMessage",
    b"(Ljava/lang/String;)V",
    false,
  )
  let pa = post_m.borrow_args(1)
  pa.set_string(0, "hello-bridge")
  post_m.invoke_void(host_obj.as_jobject(), pa)
  pa.drop_locals()
  post_m.release_args()
  @JniRuntime.check_jni()
  assert_eq(bridge.messages, [Some("hello-bridge")])

  // Verify WebView.addJavascriptInterface + WebViewClient stub non-void override
  let target = @JniRuntime.lookup_member(
    b"research/mbt/testharness/Probe",
    b"activity",
    b"()Landroid/app/Activity;",
    true,
  )
  let ctx = @AndroidContent.Context::from_jobject(
    target.invoke_static_obj(@JniRuntime.Args::make(0)).unwrap(),
  )
  let client = TestWebClient::{ super_override: { val: true } }
  let done : Ref[Bool] = { val: false }
  let failed : Ref[String] = { val: "" }
  @JniRuntime.run_on_main(fn() {
    let run = fn() raise {
      let wv = @AndroidWebkit.WebView::new(ctx)
      wv.get_settings().set_java_script_enabled(true)
      wv.add_javascript_interface(host_obj, "mbtBridge")
      let wc = @AndroidWebkit.WebViewClient::from_impl(client)
      wv.set_web_view_client(wc)
      assert_true(wc.should_override_url_loading(wv, "https://example.com"))
    }
    run() catch {
      e => failed.val = e.to_string()
    }
    done.val = true
  })
  let mut spins = 0
  while !done.val && spins < 500 {
    @JniHarness.sleep_ms(20)
    spins = spins + 1
  }
  assert_true(done.val)
  assert_eq(failed.val, "")
  assert_true(!client.super_override.val)

  // Promoted JavaIo smoke check on device
  let baos = @JavaIo.ByteArrayOutputStream::new()
  baos.write_bytes(@JniRuntime.JByteArray::from_bytes(b"OK").unwrap())
  assert_eq(baos.to_string_(), "OK")
}
