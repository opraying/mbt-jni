///|
test "CustomTabsIntent overlay helpers raise unavailable safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut checks = 0
  ignore(
    @AndroidxBrowserCustomtabs.CustomTabsIntent::make(
      toolbar_color=Some(0xFF112233),
    ),
  ) catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  let ctx = @AndroidContent.Context::from_jobject(@JniRuntime.null_object())
  let intent = @AndroidxBrowserCustomtabs.CustomTabsIntent::from_jobject(
    @JniRuntime.null_object(),
  )
  intent.open_url(ctx, "https://example.com") catch {
    e => {
      assert_true(e.is_unavailable())
      checks = checks + 1
    }
  }
  assert_eq(checks, 2)
}
