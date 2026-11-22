///|
test "http_request_bytes raises unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut failed_unavailable = false
  try {
    ignore(
      @JavaNet.http_request_bytes(
        "https://example.com/",
        method_="POST",
        headers=[("Content-Type", "application/json")],
        body=Some(b"{}"),
      ),
    )
  } catch {
    e => failed_unavailable = e.is_unavailable()
  }
  assert_true(failed_unavailable)
}

///|
test "open_http_stream raises unavailable JniError safely on host" {
  if @JniRuntime.is_android() {
    return
  }
  let mut failed_unavailable = false
  try {
    ignore(
      @JavaNet.open_http_stream(
        "https://example.com/events",
        headers=[("Accept", "text/event-stream")],
        read_timeout_ms=0,
      ),
    )
  } catch {
    e => failed_unavailable = e.is_unavailable()
  }
  assert_true(failed_unavailable)
}
