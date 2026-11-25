///|
test "AndroidWebkit exposes WebView, WebSettings, and CookieManager metadata" {
  assert_eq(
    @AndroidWebkit.WebView::static_class_name(),
    Some(b"android/webkit/WebView"),
  )
  assert_eq(
    @AndroidWebkit.WebSettings::static_class_name(),
    Some(b"android/webkit/WebSettings"),
  )
  assert_eq(
    @AndroidWebkit.CookieManager::static_class_name(),
    Some(b"android/webkit/CookieManager"),
  )
}

///|
test "AndroidWebkit overlay helpers raise unavailable safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let ws = @AndroidWebkit.WebSettings::from_jobject(@JniRuntime.null_object())
  let wv = @AndroidWebkit.WebView::from_jobject(@JniRuntime.null_object())
  let mut checks = 0

  try {
    ws.enable_js_and_dom()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ws.configure_app_defaults()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ws.set_user_agent(Some("mbt-agent/1.0"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(ws.user_agent())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(wv.configure_app_defaults())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.load_html_utf8("<html><body>hi</body></html>")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.load_url_with_headers("https://example.com", [("X-Test", "1")])
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.eval_js("1 + 1", on_result=Some(fn(_) { () }))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(wv.can_go_back_safe())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(wv.can_go_forward_safe())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(wv.go_back_if_possible())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(wv.go_forward_if_possible())
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.clear_web_cache()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.pause_all()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    wv.resume_all()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidWebkit.set_cookie_string("https://example.com", "a=1")
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    ignore(@AndroidWebkit.get_cookie_string("https://example.com"))
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  try {
    @AndroidWebkit.clear_cookies()
  } catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }

  assert_eq(checks, 18)
}
