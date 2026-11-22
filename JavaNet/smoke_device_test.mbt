///|
/// port-status: smoke
test "URI and URL basic constructors" {
  if !@JniHarness.on_device() {
    return
  }
  let uri = @JavaNet.URI::new("https://example.com/hello?a=1")
  assert_eq(uri.host(), Some("example.com"))
  let url = @JavaNet.URL::new("https://example.com/hello?a=1")
  assert_eq(url.protocol(), Some("https"))
  assert_eq(url.host(), Some("example.com"))
}

///|
/// port-status: smoke
test "open_http_stream SSE and WebSocketClient loopback integration" {
  if !@JniHarness.on_device() {
    return
  }
  // 1. Loopback SSE stream test
  let sse_server = @JavaNet.ServerSocket::new_int(0)
  defer {
    sse_server.close() catch {
      _ => ()
    }
  }
  let sse_port = sse_server.local_port()
  let sse_task = @JavaLang.Runnable::implement(() => {
    let client = sse_server.accept().unwrap()
    defer {
      client.close() catch {
        _ => ()
      }
    }
    match client.output_stream() {
      Some(os) => {
        let body = b"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\ndata: hello\n\n"
        match @JniRuntime.JByteArray::from_bytes(body) {
          Some(arr) => {
            os.write(arr)
            os.flush()
          }
          None => ()
        }
        os.close()
      }
      None => ()
    }
  })
  let sse_thread = @JavaLang.Thread::new_runnable(Some(sse_task))
  sse_thread.start()
  let stream = @JavaNet.open_http_stream(
    "http://127.0.0.1:" + sse_port.to_string() + "/sse",
    headers=[("Accept", "text/event-stream")],
    read_timeout_ms=5000,
  )
  defer stream.close()
  assert_eq(stream.status_code(), 200)
  assert_eq(stream.content_type(), Some("text/event-stream"))
  let got_sse : Array[Byte] = []
  while true {
    let chunk = stream.read_chunk()
    if chunk.length() == 0 {
      break
    }
    for i in 0..<chunk.length() {
      got_sse.push(chunk[i])
    }
  }
  assert_eq(Bytes::from_array(got_sse[:]), b"data: hello\n\n")
  sse_thread.join()

  // 2. Loopback RFC 6455 WebSocket handshake + ping/pong + text + binary + close
  let ws_server = @JavaNet.ServerSocket::new_int(0)
  defer {
    ws_server.close() catch {
      _ => ()
    }
  }
  let ws_port = ws_server.local_port()
  let ws_task = @JavaLang.Runnable::implement(() => {
    let client = ws_server.accept().unwrap()
    defer {
      client.close() catch {
        _ => ()
      }
    }
    let ins = client.input_stream().unwrap()
    let outs = client.output_stream().unwrap()
    let buf = @JniRuntime.JByteArray::make(4096).unwrap()
    let n = ins.read_array_byte(buf)
    let req_bytes = Bytes::makei(n, fn(i) { buf[i] })
    // Extract Sec-WebSocket-Key from HTTP upgrade request
    let mut key = ""
    let sb = StringBuilder()
    for i in 0..<req_bytes.length() {
      sb.write_char(req_bytes[i].to_int() |> Int::unsafe_to_char())
    }
    for part in sb.to_string().split("\r\n") {
      let s = part.to_owned()
      if s.has_prefix("Sec-WebSocket-Key:") || s.has_prefix("sec-websocket-key:") {
        match s.find(":") {
          Some(c) => {
            let v = StringBuilder()
            for j in (c + 1)..<s.length() {
              let ch = s[j].to_int() |> Int::unsafe_to_char()
              if ch != ' ' && ch != '\t' {
                v.write_char(ch)
              }
            }
            key = v.to_string()
          }
          None => ()
        }
      }
    }
    let accept = @JavaNet.ws_accept_key(key)
    let resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " +
      accept +
      "\r\n\r\n"
    let resp_bytes = Bytes::makei(resp.length(), fn(i) {
      (resp[i].to_int() & 0xFF).to_byte()
    })
    outs.write(@JniRuntime.JByteArray::from_bytes(resp_bytes).unwrap())
    // Send Ping ("hi"), then unmasked Text ("ok"), then Close (1000, "done")
    let frames = b"\x89\x02hi\x81\x02ok\x88\x06\x03\xe8done"
    outs.write(@JniRuntime.JByteArray::from_bytes(frames).unwrap())
    outs.flush()
    // Read client Pong + Close reply
    ignore(ins.read_array_byte(buf))
  })
  let ws_thread = @JavaLang.Thread::new_runnable(Some(ws_task))
  ws_thread.start()
  let ws = @JavaNet.connect_websocket(
    "ws://127.0.0.1:" + ws_port.to_string() + "/chat",
    connect_timeout_ms=5000,
    read_timeout_ms=5000,
  )
  defer {
    ws.close() catch {
      _ => ()
    }
  }
  assert_eq(ws.receive(), @JavaNet.WsFrame::Text("ok"))
  assert_eq(ws.receive(), @JavaNet.WsFrame::Close(1000, "done"))
  assert_true(ws.is_closed())
  ws_thread.join()
}
