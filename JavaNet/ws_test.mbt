///|
test "connect_websocket raises unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut failed_unavailable = false
  try {
    ignore(
      @JavaNet.connect_websocket(
        "wss://example.com/ws",
        protocols=["chat"],
        headers=[("Authorization", "Bearer test")],
      ),
    )
  } catch {
    e => failed_unavailable = e.is_unavailable()
  }
  assert_true(failed_unavailable)
}
