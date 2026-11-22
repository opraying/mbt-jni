///|
test "RFC 6455 Sec-WebSocket-Accept vector" {
  assert_eq(
    ws_accept_key("dGhlIHNhbXBsZSBub25jZQ=="),
    "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=",
  )
}

///|
test "URL parsing supports ws, wss, ports, IPv6, queries, and rejects invalid schemes" {
  let u1 = ws_parse_url("ws://example.com/chat?room=1").unwrap()
  assert_false(u1.is_tls)
  assert_eq(u1.host, "example.com")
  assert_eq(u1.port, 80)
  assert_eq(u1.target, "/chat?room=1")

  let u2 = ws_parse_url("WSS://[::1]:8443").unwrap()
  assert_true(u2.is_tls)
  assert_eq(u2.host, "::1")
  assert_eq(u2.port, 8443)
  assert_eq(u2.target, "/")

  assert_true(ws_parse_url("https://example.com/") is None)
  assert_true(ws_parse_url("ws://") is None)
  assert_true(ws_parse_url("ws://host:99999/path") is None)
}

///|
test "HTTP upgrade request and response handshake validation" {
  let parsed = ws_parse_url("wss://echo.example.com:8443/ws").unwrap()
  let req_bytes = ws_build_upgrade_request(
    parsed,
    "dGhlIHNhbXBsZSBub25jZQ==",
    ["chat", "superchat"],
    [("Origin", "https://app.example.com"), ("Host", "ignored.evil")],
  )
  let req = ws_utf8_decode(req_bytes[:]).unwrap()
  assert_true(req.has_prefix("GET /ws HTTP/1.1\r\n"))
  assert_true(req.contains("Host: echo.example.com:8443\r\n"))
  assert_true(req.contains("Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"))
  assert_true(req.contains("Sec-WebSocket-Protocol: chat, superchat\r\n"))
  assert_true(req.contains("Origin: https://app.example.com\r\n"))
  assert_false(req.contains("ignored.evil"))

  let ok_resp = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\nSec-WebSocket-Protocol: chat\r\n"
  assert_eq(
    ws_parse_upgrade_response(ok_resp, "dGhlIHNhbXBsZSBub25jZQ==", ["chat"]),
    Ok(Some("chat")),
  )

  let bad_accept = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: wrong==\r\n"
  assert_true(
    ws_parse_upgrade_response(bad_accept, "dGhlIHNhbXBsZSBub25jZQ==", [])
    is Err(_),
  )

  let missing_proto = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"
  assert_true(
    ws_parse_upgrade_response(
      missing_proto,
      "dGhlIHNhbXBsZSBub25jZQ==",
      ["chat"],
    )
    is Err(_),
  )
}

///|
test "Frame masking/unmasking and short, 126, and 127 length encoding" {
  let mask = b"\x37\xfa\x21\x3d"

  // Short frame (<= 125 bytes)
  let short_wire = ws_encode_frame(true, Text, b"Hello", mask)
  // RFC 6455 §5.7 masked "Hello" vector: 81 85 37 fa 21 3d 7f 9f 4d 51 58
  assert_eq(
    short_wire,
    b"\x81\x85\x37\xfa\x21\x3d\x7f\x9f\x4d\x51\x58",
  )
  let (f1, n1) = ws_try_decode_frame(short_wire[:]).unwrap().unwrap()
  assert_eq(n1, short_wire.length())
  assert_true(f1.fin)
  assert_true(f1.opcode == Text)
  assert_eq(f1.payload, b"Hello")

  // 16-bit extended length (126 bytes..65535 bytes)
  let med_payload = Bytes::makei(300, fn(i) { (i & 0xFF).to_byte() })
  let med_wire = ws_encode_frame(true, Binary, med_payload, mask)
  assert_eq(med_wire[1], b'\xFE') // 0x80 | 126
  assert_eq(med_wire[2], b'\x01')
  assert_eq(med_wire[3], b'\x2C')
  let (f2, n2) = ws_try_decode_frame(med_wire[:]).unwrap().unwrap()
  assert_eq(n2, med_wire.length())
  assert_eq(f2.payload, med_payload)

  // 64-bit extended length (> 65535 bytes)
  let big_payload = Bytes::makei(70000, fn(i) { ((i * 7) & 0xFF).to_byte() })
  let big_wire = ws_encode_frame(true, Binary, big_payload, mask)
  assert_eq(big_wire[1], b'\xFF') // 0x80 | 127
  assert_eq(big_wire[2], b'\x00')
  assert_eq(big_wire[7], b'\x01')
  assert_eq(big_wire[8], b'\x11')
  assert_eq(big_wire[9], b'\x70')
  let (f3, n3) = ws_try_decode_frame(big_wire[:]).unwrap().unwrap()
  assert_eq(n3, big_wire.length())
  assert_eq(f3.payload, big_payload)

  // Partial frame returns Ok(None)
  assert_true(ws_try_decode_frame(med_wire[:5]) is Ok(None))
}

///|
test "Fragmented continuation frames with interleaved Ping and UTF-8 reassembly" {
  let assembler = WsAssembler::new()
  // Split a 4-byte UTF-8 emoji "🚀" across two frames
  let full = ws_utf8_encode("hi 🚀!")
  let part1 = Bytes::makei(5, fn(i) { full[i] }) // "hi " + first 2 bytes of 🚀
  let part2 = Bytes::makei(full.length() - 5, fn(i) { full[5 + i] })
  assert_true(
    assembler.feed({ fin: false, opcode: Text, payload: part1 }) is Ok(None),
  )
  // Interleaved control Ping in the middle of fragmented message
  match assembler.feed({ fin: true, opcode: Ping, payload: b"hb" }) {
    Ok(Some(CtrlPing(p))) => assert_eq(p, b"hb")
    _ => fail("expected CtrlPing")
  }
  match assembler.feed({ fin: true, opcode: Cont, payload: part2 }) {
    Ok(Some(Msg(frame))) => assert_eq(frame, WsFrame::Text("hi 🚀!"))
    _ => fail("expected reassembled Text frame")
  }
  // Unexpected continuation after completion fails
  assert_true(
    assembler.feed({ fin: true, opcode: Cont, payload: b"x" }) is Err(_),
  )
}

///|
test "Close code 1005 normalizes to 1000 and UTF-8 reason clamps <= 123 bytes" {
  let p1 = ws_encode_close_payload(1005, "bye")
  assert_eq(ws_decode_close_payload(p1), Ok((1000, "bye")))

  // 45 * 3-byte UTF-8 chars ("中") = 135 bytes -> clamped to 41 * 3 = 123 bytes
  let long_reason = String::make(45, '中')
  let p2 = ws_encode_close_payload(1001, long_reason)
  assert_true(p2.length() <= 125)
  assert_eq(p2.length(), 2 + 123)
  let (code, decoded) = ws_decode_close_payload(p2).unwrap()
  assert_eq(code, 1001)
  assert_eq(decoded, String::make(41, '中'))

  // Empty close payload decodes to 1005, which re-encodes as 1000
  assert_eq(ws_decode_close_payload(b""), Ok((1005, "")))
  let p3 = ws_encode_close_payload(1005, "")
  assert_eq(p3, b"\x03\xe8")
}

///|
test "Malformed frames and invalid UTF-8 are rejected" {
  // Non-zero RSV1 bit
  assert_true(ws_try_decode_frame(b"\xC1\x00"[:]) is Err(_))
  // Fragmented Ping control frame
  assert_true(ws_try_decode_frame(b"\x09\x00"[:]) is Err(_))
  // Control frame payload length 126
  assert_true(ws_try_decode_frame(b"\x89\x7E\x00\x7E"[:]) is Err(_))
  // Invalid UTF-8 in text frame
  let assembler = WsAssembler::new()
  assert_true(
    assembler.feed({ fin: true, opcode: Text, payload: b"\xFF\xFE" }) is Err(_),
  )
}
