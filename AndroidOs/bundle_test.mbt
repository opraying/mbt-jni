///|
test "Bundle::of fails safely with unavailable on host" {
  if @JniRuntime.is_android() {
    return
  }
  let threw = try {
    ignore(
      @AndroidOs.Bundle::of(
        [
          ("k", @AndroidOs.BundleValue::Str("v")),
          ("n", @AndroidOs.BundleValue::Int(1)),
        ][:],
      ),
    )
    false
  } catch {
    e => e.is_unavailable()
  }
  assert_true(threw)
}
