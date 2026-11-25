///|
/// - **Overlay**: raii-async

///|
let m_ssl_factory_get_default : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocketFactory",
  b"getDefault",
  b"()Ljavax/net/SocketFactory;",
  true,
)

///|
let m_ssl_factory_create_socket : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocketFactory",
  b"createSocket",
  b"(Ljava/net/Socket;Ljava/lang/String;IZ)Ljava/net/Socket;",
  false,
)

///|
let m_ssl_socket_get_params : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocket",
  b"getSSLParameters",
  b"()Ljavax/net/ssl/SSLParameters;",
  false,
)

///|
let m_ssl_params_set_endpoint_alg : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLParameters",
  b"setEndpointIdentificationAlgorithm",
  b"(Ljava/lang/String;)V",
  false,
)

///|
let m_ssl_socket_set_params : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocket",
  b"setSSLParameters",
  b"(Ljavax/net/ssl/SSLParameters;)V",
  false,
)

///|
let m_ssl_socket_start_handshake : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocket",
  b"startHandshake",
  b"()V",
  false,
)

///|
let m_ssl_socket_get_session : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/SSLSocket",
  b"getSession",
  b"()Ljavax/net/ssl/SSLSession;",
  false,
)

///|
let m_https_default_hostname_verifier : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/HttpsURLConnection",
  b"getDefaultHostnameVerifier",
  b"()Ljavax/net/ssl/HostnameVerifier;",
  true,
)

///|
let m_hostname_verifier_verify : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"javax/net/ssl/HostnameVerifier",
  b"verify",
  b"(Ljava/lang/String;Ljavax/net/ssl/SSLSession;)Z",
  false,
)

///|
fn wrap_tls_socket(
  raw_socket : Socket,
  host : String,
  port : Int,
) -> Socket raise @JniRuntime.JniError {
  let factory_obj = match
    m_ssl_factory_get_default.invoke_static_obj(@JniRuntime.Args::make(0)) {
    Some(o) => o
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let create_args = m_ssl_factory_create_socket.borrow_args(4)
  let raw_obj = raw_socket.as_jobject()
  create_args.set_obj(0, raw_obj)
  create_args.set_string(1, host)
  create_args.set_i32(2, port)
  create_args.set_bool(3, true)
  let ssl_obj = m_ssl_factory_create_socket.invoke_obj(factory_obj, create_args)
  create_args.drop_locals()
  m_ssl_factory_create_socket.release_args()
  @JniRuntime.keepalive(raw_obj)
  @JniRuntime.keepalive(factory_obj)
  @JniRuntime.check_jni()
  let ssl_socket = match ssl_obj {
    Some(o) => Socket::from_jobject(o)
    None => raise @JniRuntime.Missing
  }
  errdefer {
    ssl_socket.close() catch {
      _ => ()
    }
  }
  let ssl_handle = ssl_socket.as_jobject()
  // Enable SNI and HTTPS endpoint hostname identification on Conscrypt/BoringSSL.
  match m_ssl_socket_get_params.invoke_obj(ssl_handle, @JniRuntime.Args::make(0)) {
    Some(params_obj) => {
      let alg_args = m_ssl_params_set_endpoint_alg.borrow_args(1)
      alg_args.set_string(0, "HTTPS")
      m_ssl_params_set_endpoint_alg.invoke_void(params_obj, alg_args)
      alg_args.drop_locals()
      m_ssl_params_set_endpoint_alg.release_args()
      @JniRuntime.check_jni()
      let set_args = m_ssl_socket_set_params.borrow_args(1)
      set_args.set_obj(0, params_obj)
      m_ssl_socket_set_params.invoke_void(ssl_handle, set_args)
      m_ssl_socket_set_params.release_args()
      @JniRuntime.keepalive(params_obj)
      @JniRuntime.check_jni()
    }
    None => @JniRuntime.check_jni()
  }
  m_ssl_socket_start_handshake.invoke_void(ssl_handle, @JniRuntime.Args::make(0))
  @JniRuntime.check_jni()
  let session_obj = match
    m_ssl_socket_get_session.invoke_obj(ssl_handle, @JniRuntime.Args::make(0)) {
    Some(s) => s
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let verifier_obj = match
    m_https_default_hostname_verifier.invoke_static_obj(
      @JniRuntime.Args::make(0),
    ) {
    Some(v) => v
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let verify_args = m_hostname_verifier_verify.borrow_args(2)
  verify_args.set_string(0, host)
  verify_args.set_obj(1, session_obj)
  let verified = m_hostname_verifier_verify.invoke_bool(verifier_obj, verify_args)
  verify_args.drop_locals()
  m_hostname_verifier_verify.release_args()
  @JniRuntime.keepalive(session_obj)
  @JniRuntime.keepalive(verifier_obj)
  @JniRuntime.keepalive(ssl_handle)
  @JniRuntime.check_jni()
  if !verified {
    raise @JniRuntime.Missing
  }
  ssl_socket
}

///|
fn write_all_bytes(
  output : @JavaIo.OutputStream,
  data : Bytes,
) -> Unit raise @JniRuntime.JniError {
  if data.length() == 0 {
    return
  }
  let arr = match @JniRuntime.JByteArray::from_bytes(data) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  output.write(arr)
  output.flush()
}

///|
fn random_bytes(rng : @JavaSecurity.SecureRandom, len : Int) -> Bytes raise @JniRuntime.JniError {
  let arr = match @JniRuntime.JByteArray::make(len) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  rng.next_bytes(arr)
  @JniRuntime.check_jni()
  arr.to_bytes()
}

///|
fn find_http_head_end(buf : Array[Byte]) -> Int? {
  let n = buf.length()
  if n < 4 {
    return None
  }
  for i in 0..<(n - 3) {
    if buf[i] == b'\r' &&
      buf[i + 1] == b'\n' &&
      buf[i + 2] == b'\r' &&
      buf[i + 3] == b'\n' {
      return Some(i)
    }
  }
  None
}

///|
fn read_upgrade_head(
  input : @JavaIo.InputStream,
  rx_buf : Array[Byte],
) -> String raise @JniRuntime.JniError {
  let chunk = match @JniRuntime.JByteArray::make(4096) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  while true {
    match find_http_head_end(rx_buf) {
      Some(end_idx) => {
        let head_bytes = Bytes::makei(end_idx, fn(i) { rx_buf[i] })
        let rest_start = end_idx + 4
        let rest_len = rx_buf.length() - rest_start
        for i in 0..<rest_len {
          rx_buf[i] = rx_buf[rest_start + i]
        }
        while rx_buf.length() > rest_len {
          ignore(rx_buf.pop())
        }
        match ws_utf8_decode(head_bytes[:]) {
          Some(s) => return s
          None => raise @JniRuntime.Missing
        }
      }
      None => ()
    }
    if rx_buf.length() >= 65536 {
      raise @JniRuntime.Missing
    }
    let n = input.read_array_byte(chunk)
    if n < 0 {
      raise @JniRuntime.Missing
    }
    for i in 0..<n {
      rx_buf.push(chunk[i])
    }
  }
  ""
}

///|
/// RFC 6455 WebSocket client backed by `@JavaNet.Socket` (`ws://`) and
/// `javax.net.ssl.SSLSocketFactory` (`wss://` Conscrypt/BoringSSL TLS with SNI
/// and HTTPS hostname verification).
pub struct WebSocketClient {
  priv socket : Socket
  priv input : @JavaIo.InputStream
  priv output : @JavaIo.OutputStream
  priv rng : @JavaSecurity.SecureRandom
  priv negotiated_protocol : String?
  priv rx_buf : Array[Byte]
  priv mut rx_pos : Int
  priv assembler : WsAssembler
  priv mut closed : Bool
  priv mut close_sent : Bool
}

///|
/// Connect to a `ws://` or `wss://` endpoint and perform the RFC 6455 HTTP upgrade handshake.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn connect_websocket(
  url : String,
  protocols? : ArrayView[String] = [],
  headers? : ArrayView[(String, String)] = [],
  connect_timeout_ms? : Int = 30000,
  read_timeout_ms? : Int = 0,
) -> WebSocketClient raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let parsed = match ws_parse_url(url) {
    Some(p) => p
    None => raise @JniRuntime.Missing
  }
  let raw_socket = Socket::new()
  errdefer {
    raw_socket.close() catch {
      _ => ()
    }
  }
  let addr = InetSocketAddress::new_string_int(parsed.host, parsed.port)
  raw_socket.connect_int(addr, connect_timeout_ms)
  raw_socket.set_so_timeout(read_timeout_ms)
  raw_socket.set_tcp_no_delay(true)
  let socket = if parsed.is_tls {
    wrap_tls_socket(raw_socket, parsed.host, parsed.port)
  } else {
    raw_socket
  }
  errdefer {
    socket.close() catch {
      _ => ()
    }
  }
  let input = match socket.input_stream() {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  errdefer {
    input.close() catch {
      _ => ()
    }
  }
  let output = match socket.output_stream() {
    Some(s) => s
    None => raise @JniRuntime.Missing
  }
  errdefer {
    output.close() catch {
      _ => ()
    }
  }
  let rng = @JavaSecurity.SecureRandom::new()
  @JniRuntime.check_jni()
  let sec_key = ws_base64_encode(random_bytes(rng, 16))
  let req = ws_build_upgrade_request(parsed, sec_key, protocols, headers)
  write_all_bytes(output, req)
  let rx_buf : Array[Byte] = []
  let head = read_upgrade_head(input, rx_buf)
  let negotiated_protocol = match
    ws_parse_upgrade_response(head, sec_key, protocols) {
    Ok(p) => p
    Err(_) => raise @JniRuntime.Missing
  }
  {
    socket,
    input,
    output,
    rng,
    negotiated_protocol,
    rx_buf,
    rx_pos: 0,
    assembler: WsAssembler::new(),
    closed: false,
    close_sent: false,
  }
}

///|
/// Negotiated `Sec-WebSocket-Protocol`, if any.
pub fn WebSocketClient::subprotocol(self : WebSocketClient) -> String? {
  self.negotiated_protocol
}

///|
/// True once the WebSocket connection has been closed.
pub fn WebSocketClient::is_closed(self : WebSocketClient) -> Bool {
  self.closed
}

///|
fn WebSocketClient::send_raw_frame(
  self : WebSocketClient,
  fin : Bool,
  opcode : WsOpcode,
  payload : Bytes,
) -> Unit raise @JniRuntime.JniError {
  if self.closed {
    raise @JniRuntime.Missing
  }
  let mask = random_bytes(self.rng, 4)
  let wire = ws_encode_frame(fin, opcode, payload, mask)
  write_all_bytes(self.output, wire)
}

///|
/// Send a UTF-8 text message frame.
pub fn WebSocketClient::send_text(
  self : WebSocketClient,
  text : String,
) -> Unit raise @JniRuntime.JniError {
  self.send_raw_frame(true, Text, ws_utf8_encode(text))
}

///|
/// Send a binary message frame.
pub fn WebSocketClient::send_binary(
  self : WebSocketClient,
  data : Bytes,
) -> Unit raise @JniRuntime.JniError {
  self.send_raw_frame(true, Binary, data)
}

///|
/// Send a WebSocket `Ping` control frame (payload clamped to `<= 125` bytes).
pub fn WebSocketClient::ping(
  self : WebSocketClient,
  data? : Bytes = b"",
) -> Unit raise @JniRuntime.JniError {
  let payload = if data.length() > 125 {
    Bytes::makei(125, fn(i) { data[i] })
  } else {
    data
  }
  self.send_raw_frame(true, Ping, payload)
}

///|
fn WebSocketClient::compact_rx(self : WebSocketClient) -> Unit {
  if self.rx_pos == 0 {
    return
  }
  let rem = self.rx_buf.length() - self.rx_pos
  if rem == 0 {
    self.rx_buf.clear()
    self.rx_pos = 0
    return
  }
  if self.rx_pos >= 4096 {
    for i in 0..<rem {
      self.rx_buf[i] = self.rx_buf[self.rx_pos + i]
    }
    while self.rx_buf.length() > rem {
      ignore(self.rx_buf.pop())
    }
    self.rx_pos = 0
  }
}

///|
fn WebSocketClient::read_raw_frame(
  self : WebSocketClient,
) -> WsRawFrame raise @JniRuntime.JniError {
  let chunk = match @JniRuntime.JByteArray::make(8192) {
    Some(a) => a
    None => raise @JniRuntime.Missing
  }
  while true {
    if self.rx_pos < self.rx_buf.length() {
      let avail = self.rx_buf.length() - self.rx_pos
      let view_bytes = Bytes::makei(avail, fn(i) { self.rx_buf[self.rx_pos + i] })
      match ws_try_decode_frame(view_bytes[:]) {
        Ok(Some((frame, consumed))) => {
          self.rx_pos = self.rx_pos + consumed
          self.compact_rx()
          return frame
        }
        Ok(None) => ()
        Err(_) => raise @JniRuntime.Missing
      }
    }
    let n = self.input.read_array_byte(chunk)
    if n < 0 {
      raise @JniRuntime.Missing
    }
    for i in 0..<n {
      self.rx_buf.push(chunk[i])
    }
  }
  abort("unreachable")
}

///|
/// Receive the next complete `WsFrame` (`Text`, `Binary`, or `Close`).
/// Automatically replies with `Pong` to incoming `Ping` frames, reassembles
/// fragmented continuation frames, and sends a normalized `Close` reply
/// (`1005 -> 1000`, reason `<= 123` bytes) upon receiving a peer `Close` frame.
pub fn WebSocketClient::receive(
  self : WebSocketClient,
) -> WsFrame raise @JniRuntime.JniError {
  if self.closed {
    raise @JniRuntime.Missing
  }
  while true {
    let raw = self.read_raw_frame()
    match self.assembler.feed(raw) {
      Err(_) => raise @JniRuntime.Missing
      Ok(None) => ()
      Ok(Some(CtrlPing(payload))) => {
        let reply = if payload.length() > 125 {
          Bytes::makei(125, fn(i) { payload[i] })
        } else {
          payload
        }
        self.send_raw_frame(true, Pong, reply)
      }
      Ok(Some(CtrlPong)) => ()
      Ok(Some(CtrlClose(code, reason))) => {
        if !self.close_sent {
          let close_payload = ws_encode_close_payload(code, reason)
          self.send_raw_frame(true, Close, close_payload) catch {
            _ => ()
          }
          self.close_sent = true
        }
        self.shutdown_transport()
        return WsFrame::Close(code, reason)
      }
      Ok(Some(Msg(msg))) => return msg
    }
  }
  abort("unreachable")
}

///|
fn WebSocketClient::shutdown_transport(self : WebSocketClient) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  self.input.close() catch {
    _ => ()
  }
  self.output.close() catch {
    _ => ()
  }
  self.socket.close() catch {
    _ => ()
  }
}

///|
/// Send a masked WebSocket `Close` frame (`1005 -> 1000`, UTF-8 `reason` clamped
/// to `<= 123` bytes) if not already sent, and close the underlying socket/streams.
pub fn WebSocketClient::close(
  self : WebSocketClient,
  code? : Int = 1000,
  reason? : String = "",
) -> Unit raise @JniRuntime.JniError {
  if self.closed {
    return
  }
  defer self.shutdown_transport()
  if !self.close_sent {
    self.close_sent = true
    let payload = ws_encode_close_payload(code, reason)
    let mask = random_bytes(self.rng, 4)
    let wire = ws_encode_frame(true, Close, payload, mask)
    write_all_bytes(self.output, wire)
  }
}
