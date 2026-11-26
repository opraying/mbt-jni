///|
/// - **Overlay**: sum-view

///|
/// A decoded RFC 6455 WebSocket application or close frame.
#derive(Eq, Debug)
pub(all) enum WsFrame {
  Text(String)
  Binary(Bytes)
  Close(Int32, String)
}

///|
pub impl Show for WsFrame with fn output(self, logger) {
  match self {
    Text(s) => logger.write_string("Text(" + s + ")")
    Binary(b) =>
      logger.write_string("Binary(" + b.length().to_string() + " bytes)")
    Close(code, reason) =>
      logger.write_string("Close(" + code.to_string() + ", " + reason + ")")
  }
}

///|
pub extend WsFrame with Eq::{equal, not_equal}

///|
pub extend WsFrame with @debug.Debug::{to_repr}

///|
pub extend WsFrame with Show::{output, to_string}

///|
#derive(Eq)
priv enum WsOpcode {
  Cont
  Text
  Binary
  Close
  Ping
  Pong
}

///|
priv struct WsRawFrame {
  fin : Bool
  opcode : WsOpcode
  payload : Bytes
}

///|
priv struct WsUrl {
  is_tls : Bool
  host : String
  port : Int32
  target : String
}

///|
priv enum WsFeedEvent {
  Msg(WsFrame)
  CtrlPing(Bytes)
  CtrlPong
  CtrlClose(Int32, String)
}

///|
priv struct WsAssembler {
  mut frag_opcode : WsOpcode?
  frag_chunks : Array[Bytes]
}

///|
fn WsAssembler::new() -> WsAssembler {
  { frag_opcode: None, frag_chunks: [], }
}

///|
fn ws_opcode_byte(op : WsOpcode) -> Byte {
  match op {
    Cont => b'\x00'
    Text => b'\x01'
    Binary => b'\x02'
    Close => b'\x08'
    Ping => b'\x09'
    Pong => b'\x0A'
  }
}

///|
fn ws_parse_opcode(b : Int32) -> WsOpcode? {
  match b {
    0x0 => Some(Cont)
    0x1 => Some(Text)
    0x2 => Some(Binary)
    0x8 => Some(Close)
    0x9 => Some(Ping)
    0xA => Some(Pong)
    _ => None
  }
}

///|
fn ws_is_control(op : WsOpcode) -> Bool {
  match op {
    Close | Ping | Pong => true
    _ => false
  }
}

///|
fn ws_utf8_encode_into(buf : Array[Byte], cp : Int32) -> Unit {
  if cp < 0x80 {
    buf.push(cp.to_byte())
  } else if cp < 0x800 {
    buf.push((0xC0 | (cp >> 6)).to_byte())
    buf.push((0x80 | (cp & 0x3F)).to_byte())
  } else if cp < 0x10000 {
    buf.push((0xE0 | (cp >> 12)).to_byte())
    buf.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buf.push((0x80 | (cp & 0x3F)).to_byte())
  } else {
    buf.push((0xF0 | (cp >> 18)).to_byte())
    buf.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
    buf.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
    buf.push((0x80 | (cp & 0x3F)).to_byte())
  }
}

///|
fn ws_utf8_cp_len(cp : Int32) -> Int32 {
  if cp < 0x80 {
    1
  } else if cp < 0x800 {
    2
  } else if cp < 0x10000 {
    3
  } else {
    4
  }
}

///|
fn ws_utf8_encode(text : String) -> Bytes {
  let buf : Array[Byte] = []
  for c in text {
    ws_utf8_encode_into(buf, c.to_int())
  }
  Bytes::from_array(buf[:])
}

///|
fn ws_utf8_encode_clamped(text : String, max_bytes : Int32) -> Bytes {
  let buf : Array[Byte] = []
  for c in text {
    let cp = c.to_int()
    let need = ws_utf8_cp_len(cp)
    if buf.length() + need > max_bytes {
      break
    }
    ws_utf8_encode_into(buf, cp)
  }
  Bytes::from_array(buf[:])
}

///|
fn ws_utf8_decode(bytes : BytesView) -> String? {
  let buf = StringBuilder()
  let n = bytes.length()
  let mut i = 0
  while i < n {
    let b0 = bytes[i].to_int()
    if b0 < 0x80 {
      buf.write_char(Int32::unsafe_to_char(b0))
      i = i + 1
    } else if b0 >= 0xC2 && b0 <= 0xDF {
      if i + 1 >= n {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      if (b1 & 0xC0) != 0x80 {
        return None
      }
      let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      buf.write_char(Int32::unsafe_to_char(cp))
      i = i + 2
    } else if b0 >= 0xE0 && b0 <= 0xEF {
      if i + 2 >= n {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        return None
      }
      if b0 == 0xE0 && b1 < 0xA0 {
        return None
      }
      if b0 == 0xED && b1 >= 0xA0 {
        return None
      }
      let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      buf.write_char(Int32::unsafe_to_char(cp))
      i = i + 3
    } else if b0 >= 0xF0 && b0 <= 0xF4 {
      if i + 3 >= n {
        return None
      }
      let b1 = bytes[i + 1].to_int()
      let b2 = bytes[i + 2].to_int()
      let b3 = bytes[i + 3].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        return None
      }
      if b0 == 0xF0 && b1 < 0x90 {
        return None
      }
      if b0 == 0xF4 && b1 > 0x8F {
        return None
      }
      let cp = ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F)
      buf.write_char(Int32::unsafe_to_char(cp))
      i = i + 4
    } else {
      return None
    }
  }
  Some(buf.to_string())
}

///|
fn ws_rotl32(x : UInt32, n : Int32) -> UInt32 {
  (x << n) | (x >> (32 - n))
}

///|
/// FIPS 180-4 SHA-1 digest returning 20 bytes.
fn ws_sha1(data : Bytes) -> Bytes {
  let msg_len = data.length()
  let bit_len = msg_len.to_uint64() * 8UL
  let rem = (msg_len + 1) % 64
  let pad_zeros = if rem <= 56 { 56 - rem } else { 64 - rem + 56 }
  let total_len = msg_len + 1 + pad_zeros + 8
  let padded : FixedArray[Byte] = FixedArray::make(total_len, b'\x00')
  for i in 0..<msg_len {
    padded[i] = data[i]
  }
  padded[msg_len] = b'\x80'
  for i in 0..<8 {
    let shift = (7 - i) * 8
    padded[total_len - 8 + i] = ((bit_len >> shift) & 0xFFUL).to_byte()
  }
  let mut h0 : UInt32 = 0x67452301U
  let mut h1 : UInt32 = 0xEFCDAB89U
  let mut h2 : UInt32 = 0x98BADCFEU
  let mut h3 : UInt32 = 0x10325476U
  let mut h4 : UInt32 = 0xC3D2E1F0U
  let w : FixedArray[UInt32] = FixedArray::make(80, 0U)
  let mut off = 0
  while off < total_len {
    for t in 0..<16 {
      let base = off + t * 4
      w[t] = (padded[base].to_uint() << 24) |
        (padded[base + 1].to_uint() << 16) |
        (padded[base + 2].to_uint() << 8) |
        padded[base + 3].to_uint()
    }
    for t in 16..<80 {
      w[t] = ws_rotl32(w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16], 1)
    }
    let mut a = h0
    let mut b = h1
    let mut c = h2
    let mut d = h3
    let mut e = h4
    for t in 0..<80 {
      let (f, k) = if t < 20 {
        ((b & c) | (b.lnot() & d), 0x5A827999U)
      } else if t < 40 {
        (b ^ c ^ d, 0x6ED9EBA1U)
      } else if t < 60 {
        ((b & c) | (b & d) | (c & d), 0x8F1BBCDCU)
      } else {
        (b ^ c ^ d, 0xCA62C1D6U)
      }
      let temp = ws_rotl32(a, 5) + f + e + k + w[t]
      e = d
      d = c
      c = ws_rotl32(b, 30)
      b = a
      a = temp
    }
    h0 = h0 + a
    h1 = h1 + b
    h2 = h2 + c
    h3 = h3 + d
    h4 = h4 + e
    off = off + 64
  }
  let out : FixedArray[Byte] = FixedArray::make(20, b'\x00')
  let hs = [h0, h1, h2, h3, h4]
  for idx in 0..<5 {
    let v = hs[idx]
    out[idx * 4] = ((v >> 24) & 0xFFU).to_byte()
    out[idx * 4 + 1] = ((v >> 16) & 0xFFU).to_byte()
    out[idx * 4 + 2] = ((v >> 8) & 0xFFU).to_byte()
    out[idx * 4 + 3] = (v & 0xFFU).to_byte()
  }
  Bytes::from_array(out[:])
}

///|
let ws_b64_alpha : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
fn ws_base64_encode(data : Bytes) -> String {
  let n = data.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let b0 = data[i].to_int()
    let has1 = i + 1 < n
    let has2 = i + 2 < n
    let b1 = if has1 { data[i + 1].to_int() } else { 0 }
    let b2 = if has2 { data[i + 2].to_int() } else { 0 }
    let triple = (b0 << 16) | (b1 << 8) | b2
    buf.write_char(
      ws_b64_alpha[(triple >> 18) & 0x3F].to_int() |> Int32::unsafe_to_char(),
    )
    buf.write_char(
      ws_b64_alpha[(triple >> 12) & 0x3F].to_int() |> Int32::unsafe_to_char(),
    )
    if has1 {
      buf.write_char(
        ws_b64_alpha[(triple >> 6) & 0x3F].to_int() |> Int32::unsafe_to_char(),
      )
    } else {
      buf.write_char('=')
    }
    if has2 {
      buf.write_char(
        ws_b64_alpha[triple & 0x3F].to_int() |> Int32::unsafe_to_char(),
      )
    } else {
      buf.write_char('=')
    }
    i = i + 3
  }
  buf.to_string()
}

///|
/// Compute the RFC 6455 `Sec-WebSocket-Accept` digest for a `Sec-WebSocket-Key`.
pub fn ws_accept_key(sec_key : String) -> String {
  let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
  ws_base64_encode(ws_sha1(ws_utf8_encode(sec_key + magic)))
}

///|
fn ws_ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    if c >= 'A' && c <= 'Z' {
      buf.write_char(c.to_ascii_lowercase())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn ws_trim(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end &&
        (
          chars[start] == ' ' ||
          chars[start] == '\t' ||
          chars[start] == '\r' ||
          chars[start] == '\n'
        ) {
    start = start + 1
  }
  while end > start &&
        (
          chars[end - 1] == ' ' ||
          chars[end - 1] == '\t' ||
          chars[end - 1] == '\r' ||
          chars[end - 1] == '\n'
        ) {
    end = end - 1
  }
  let buf = StringBuilder()
  for i in start..<end {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn ws_parse_port(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut val = 0
  for c in s {
    if c < '0' || c > '9' {
      return None
    }
    val = val * 10 + (c.to_int() - '0'.to_int())
    if val > 65535 {
      return None
    }
  }
  if val < 1 {
    None
  } else {
    Some(val)
  }
}

///|
fn ws_substr(s : String, start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  for i in start..<end {
    buf.write_char(s[i].to_int() |> Int32::unsafe_to_char())
  }
  buf.to_string()
}

///|
fn ws_parse_url(url : String) -> WsUrl? {
  let lower = ws_ascii_lower(url)
  let (is_tls, rest_start, default_port) = if lower.has_prefix("wss://") {
    (true, 6, 443)
  } else if lower.has_prefix("ws://") {
    (false, 5, 80)
  } else {
    return None
  }
  let without_frag = match url.find("#") {
    Some(at) =>
      if at >= rest_start {
        ws_substr(url, 0, at)
      } else {
        return None
      }
    None => url
  }
  let n = without_frag.length()
  let mut slash_idx = n
  let mut query_idx = n
  for i in rest_start..<n {
    let c = without_frag[i].to_int() |> Int32::unsafe_to_char()
    if c == '/' && slash_idx == n {
      slash_idx = i
      break
    }
    if c == '?' && query_idx == n {
      query_idx = i
    }
  }
  let auth_end = if slash_idx < query_idx { slash_idx } else { query_idx }
  if auth_end <= rest_start {
    return None
  }
  let authority = ws_substr(without_frag, rest_start, auth_end)
  let target = if slash_idx < n {
    ws_substr(without_frag, slash_idx, n)
  } else if query_idx < n {
    "/" + ws_substr(without_frag, query_idx, n)
  } else {
    "/"
  }
  let (host, port) = if authority.has_prefix("[") {
    match authority.find("]") {
      Some(close_br) => {
        let h = ws_substr(authority, 1, close_br)
        if h.length() == 0 {
          return None
        }
        if close_br + 1 == authority.length() {
          (h, default_port)
        } else if authority[close_br + 1] == ':' {
          let p_str = ws_substr(authority, close_br + 2, authority.length())
          match ws_parse_port(p_str) {
            Some(p) => (h, p)
            None => return None
          }
        } else {
          return None
        }
      }
      None => return None
    }
  } else {
    match authority.rev_find(":") {
      Some(colon) => {
        let h = ws_substr(authority, 0, colon)
        let p_str = ws_substr(authority, colon + 1, authority.length())
        if h.length() == 0 {
          return None
        }
        match ws_parse_port(p_str) {
          Some(p) => (h, p)
          None => return None
        }
      }
      None => (authority, default_port)
    }
  }
  if host.length() == 0 {
    return None
  }
  Some({ is_tls, host, port, target, })
}

///|
fn ws_has_crlf(s : String) -> Bool {
  s.contains("\r") || s.contains("\n")
}

///|
fn ws_is_reserved_upgrade_header(lower_name : String) -> Bool {
  lower_name == "host" ||
  lower_name == "upgrade" ||
  lower_name == "connection" ||
  lower_name == "sec-websocket-key" ||
  lower_name == "sec-websocket-version" ||
  lower_name == "sec-websocket-protocol"
}

///|
fn ws_build_upgrade_request(
  parsed : WsUrl,
  sec_key : String,
  protocols : ArrayView[String],
  headers : ArrayView[(String, String)],
) -> Bytes {
  let buf = StringBuilder()
  let host_part = if parsed.host.contains(":") {
    "[" + parsed.host + "]"
  } else {
    parsed.host
  }
  let default_port = if parsed.is_tls { 443 } else { 80 }
  let host_header = if parsed.port == default_port {
    host_part
  } else {
    host_part + ":" + parsed.port.to_string()
  }
  buf.write_string("GET ")
  buf.write_string(parsed.target)
  buf.write_string(" HTTP/1.1\r\n")
  buf.write_string("Host: ")
  buf.write_string(host_header)
  buf.write_string("\r\n")
  buf.write_string("Upgrade: websocket\r\n")
  buf.write_string("Connection: Upgrade\r\n")
  buf.write_string("Sec-WebSocket-Key: ")
  buf.write_string(sec_key)
  buf.write_string("\r\n")
  buf.write_string("Sec-WebSocket-Version: 13\r\n")
  if protocols.length() > 0 {
    buf.write_string("Sec-WebSocket-Protocol: ")
    for i, proto in protocols {
      if i > 0 {
        buf.write_string(", ")
      }
      buf.write_string(ws_trim(proto))
    }
    buf.write_string("\r\n")
  }
  for pair in headers {
    let k = ws_trim(pair.0)
    let v = ws_trim(pair.1)
    if k.length() == 0 || ws_has_crlf(k) || ws_has_crlf(v) {
      continue
    }
    if ws_is_reserved_upgrade_header(ws_ascii_lower(k)) {
      continue
    }
    buf.write_string(k)
    buf.write_string(": ")
    buf.write_string(v)
    buf.write_string("\r\n")
  }
  buf.write_string("\r\n")
  ws_utf8_encode(buf.to_string())
}

///|
fn ws_header_has_token(value : String, token_lower : String) -> Bool {
  for part in value.split(",") {
    if ws_ascii_lower(ws_trim(part.to_owned())) == token_lower {
      return true
    }
  }
  false
}

///|
fn ws_parse_upgrade_response(
  raw_head : String,
  sec_key : String,
  requested_protocols : ArrayView[String],
) -> Result[String?, String] {
  let lines : Array[String] = []
  for part in raw_head.split("\r\n") {
    lines.push(part.to_owned())
  }
  if lines.length() == 0 {
    return Err("empty handshake response")
  }
  let status_line = lines[0]
  if !status_line.has_prefix("HTTP/1.1 101") {
    return Err("expected HTTP/1.1 101, got: " + status_line)
  }
  let mut upgrade_ok = false
  let mut connection_ok = false
  let mut accept_val : String? = None
  let mut proto_val : String? = None
  for i in 1..<lines.length() {
    let line = lines[i]
    if line.length() == 0 {
      continue
    }
    match line.find(":") {
      None => ()
      Some(colon) => {
        let name = ws_ascii_lower(ws_trim(ws_substr(line, 0, colon)))
        let val = ws_trim(ws_substr(line, colon + 1, line.length()))
        if name == "upgrade" {
          if ws_header_has_token(val, "websocket") {
            upgrade_ok = true
          }
        } else if name == "connection" {
          if ws_header_has_token(val, "upgrade") {
            connection_ok = true
          }
        } else if name == "sec-websocket-accept" {
          accept_val = Some(val)
        } else if name == "sec-websocket-protocol" {
          proto_val = Some(val)
        }
      }
    }
  }
  if !upgrade_ok {
    return Err("missing Upgrade: websocket header")
  }
  if !connection_ok {
    return Err("missing Connection: Upgrade header")
  }
  let expected_accept = ws_accept_key(sec_key)
  match accept_val {
    Some(got) =>
      if got != expected_accept {
        return Err("Sec-WebSocket-Accept mismatch")
      }
    None => return Err("missing Sec-WebSocket-Accept header")
  }
  if requested_protocols.length() > 0 {
    match proto_val {
      None => return Err("server omitted negotiated Sec-WebSocket-Protocol")
      Some(p) => {
        if p.length() == 0 {
          return Err("server returned empty Sec-WebSocket-Protocol")
        }
        let mut matched = false
        for req in requested_protocols {
          if ws_trim(req) == p {
            matched = true
            break
          }
        }
        if !matched {
          return Err("server returned unrequested Sec-WebSocket-Protocol: " + p)
        }
        Ok(Some(p))
      }
    }
  } else {
    match proto_val {
      Some(_) => Err("server returned unexpected Sec-WebSocket-Protocol")
      None => Ok(None)
    }
  }
}

///|
/// Normalize close code (`1005 -> 1000`) and clamp UTF-8 reason to `<= 123` bytes
/// at a valid UTF-8 codepoint boundary.
fn ws_normalize_close(code : Int32, reason : String) -> (Int32, Bytes) {
  let norm_code = if code == 1005 || code <= 0 { 1000 } else { code }
  let reason_bytes = ws_utf8_encode_clamped(reason, 123)
  (norm_code, reason_bytes)
}

///|
fn ws_encode_close_payload(code : Int32, reason : String) -> Bytes {
  let (norm_code, reason_bytes) = ws_normalize_close(code, reason)
  let out : FixedArray[Byte] = FixedArray::make(
    2 + reason_bytes.length(),
    b'\x00',
  )
  out[0] = ((norm_code >> 8) & 0xFF).to_byte()
  out[1] = (norm_code & 0xFF).to_byte()
  for i in 0..<reason_bytes.length() {
    out[2 + i] = reason_bytes[i]
  }
  Bytes::from_array(out[:])
}

///|
fn ws_decode_close_payload(payload : Bytes) -> Result[(Int32, String), String] {
  let n = payload.length()
  if n == 0 {
    return Ok((1005, ""))
  }
  if n == 1 {
    return Err("close frame payload length 1 is invalid")
  }
  let code = (payload[0].to_int() << 8) | payload[1].to_int()
  match ws_utf8_decode(payload[2:]) {
    Some(reason) => Ok((code, reason))
    None => Err("invalid UTF-8 in close reason")
  }
}

///|
fn ws_encode_frame(
  fin : Bool,
  opcode : WsOpcode,
  payload : Bytes,
  mask : Bytes,
) -> Bytes {
  let len = payload.length()
  let hdr_len = if len <= 125 { 6 } else if len <= 65535 { 8 } else { 14 }
  let out : FixedArray[Byte] = FixedArray::make(hdr_len + len, b'\x00')
  let fin_bit : Int32 = if fin { 0x80 } else { 0 }
  out[0] = (fin_bit | ws_opcode_byte(opcode).to_int()).to_byte()
  let mut mask_off = 2
  if len <= 125 {
    out[1] = (0x80 | len).to_byte()
  } else if len <= 65535 {
    out[1] = (0x80 | 126).to_byte()
    out[2] = ((len >> 8) & 0xFF).to_byte()
    out[3] = (len & 0xFF).to_byte()
    mask_off = 4
  } else {
    out[1] = (0x80 | 127).to_byte()
    let len64 = len.to_uint64()
    for i in 0..<8 {
      let shift = (7 - i) * 8
      out[2 + i] = ((len64 >> shift) & 0xFFUL).to_byte()
    }
    mask_off = 10
  }
  for i in 0..<4 {
    out[mask_off + i] = mask[i]
  }
  let data_off = mask_off + 4
  for i in 0..<len {
    out[data_off + i] = payload[i] ^ mask[i & 3]
  }
  Bytes::from_array(out[:])
}

///|
fn ws_try_decode_frame(buf : BytesView) -> Result[(WsRawFrame, Int32)?, String] {
  let avail = buf.length()
  if avail < 2 {
    return Ok(None)
  }
  let b0 = buf[0].to_int()
  let b1 = buf[1].to_int()
  if (b0 & 0x70) != 0 {
    return Err("non-zero RSV bits")
  }
  let fin = (b0 & 0x80) != 0
  let opcode = match ws_parse_opcode(b0 & 0x0F) {
    Some(op) => op
    None => return Err("unsupported WebSocket opcode")
  }
  let masked = (b1 & 0x80) != 0
  let len7 = b1 & 0x7F
  if ws_is_control(opcode) {
    if !fin {
      return Err("fragmented control frame")
    }
    if len7 > 125 {
      return Err("control frame payload exceeds 125 bytes")
    }
  }
  let mut pos = 2
  let payload_len : Int32 = if len7 <= 125 {
    len7
  } else if len7 == 126 {
    if avail < 4 {
      return Ok(None)
    }
    pos = 4
    (buf[2].to_int() << 8) | buf[3].to_int()
  } else {
    if avail < 10 {
      return Ok(None)
    }
    if (buf[2].to_int() & 0x80) != 0 {
      return Err("64-bit payload length has MSB set")
    }
    let mut len64 : UInt64 = 0UL
    for i in 0..<8 {
      len64 = (len64 << 8) | buf[2 + i].to_uint64()
    }
    if len64 > 0x7FFF_FFFFUL {
      return Err("frame payload too large")
    }
    pos = 10
    len64.to_int()
  }
  let mask_len = if masked { 4 } else { 0 }
  if avail - pos < mask_len + payload_len {
    return Ok(None)
  }
  let payload = if masked {
    let m0 = buf[pos]
    let m1 = buf[pos + 1]
    let m2 = buf[pos + 2]
    let m3 = buf[pos + 3]
    let data_start = pos + 4
    Bytes::makei(payload_len, fn(i) {
      let m = match i & 3 {
        0 => m0
        1 => m1
        2 => m2
        _ => m3
      }
      buf[data_start + i] ^ m
    })
  } else {
    let data_start = pos
    Bytes::makei(payload_len, fn(i) { buf[data_start + i] })
  }
  let total = pos + mask_len + payload_len
  Ok(Some(({ fin, opcode, payload, }, total)))
}

///|
fn ws_concat_bytes(chunks : Array[Bytes]) -> Bytes {
  let mut total = 0
  for c in chunks {
    total = total + c.length()
  }
  let out : FixedArray[Byte] = FixedArray::make(total, b'\x00')
  let mut off = 0
  for c in chunks {
    for i in 0..<c.length() {
      out[off + i] = c[i]
    }
    off = off + c.length()
  }
  Bytes::from_array(out[:])
}

///|
fn WsAssembler::feed(
  self : WsAssembler,
  frame : WsRawFrame,
) -> Result[WsFeedEvent?, String] {
  match frame.opcode {
    Ping => Ok(Some(CtrlPing(frame.payload)))
    Pong => Ok(Some(CtrlPong))
    Close =>
      match ws_decode_close_payload(frame.payload) {
        Ok((code, reason)) => Ok(Some(CtrlClose(code, reason)))
        Err(e) => Err(e)
      }
    Text | Binary => {
      if self.frag_opcode is Some(_) {
        return Err("interleaved data frame inside fragmented message")
      }
      if frame.fin {
        if frame.opcode == Text {
          match ws_utf8_decode(frame.payload[:]) {
            Some(s) => Ok(Some(Msg(WsFrame::Text(s))))
            None => Err("invalid UTF-8 in text frame")
          }
        } else {
          Ok(Some(Msg(WsFrame::Binary(frame.payload))))
        }
      } else {
        self.frag_opcode = Some(frame.opcode)
        self.frag_chunks.clear()
        self.frag_chunks.push(frame.payload)
        Ok(None)
      }
    }
    Cont =>
      match self.frag_opcode {
        None => Err("unexpected continuation frame")
        Some(op) => {
          self.frag_chunks.push(frame.payload)
          if !frame.fin {
            return Ok(None)
          }
          let full = ws_concat_bytes(self.frag_chunks)
          self.frag_opcode = None
          self.frag_chunks.clear()
          if op == Text {
            match ws_utf8_decode(full[:]) {
              Some(s) => Ok(Some(Msg(WsFrame::Text(s))))
              None => Err("invalid UTF-8 in fragmented text message")
            }
          } else {
            Ok(Some(Msg(WsFrame::Binary(full))))
          }
        }
      }
  }
}
