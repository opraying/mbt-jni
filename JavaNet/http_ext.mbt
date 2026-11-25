///|
/// - **Overlay**: raii-async

///|
fn read_stream_all_bytes(
  stream : @JavaIo.InputStream,
) -> Bytes raise @JniRuntime.JniError {
  errdefer {
    stream.close() catch {
      _ => ()
    }
  }
  let arr = stream.read_all_bytes()
  stream.close()
  arr.to_bytes()
}

///|
fn prepare_http_connection(
  url : String,
  method_ : String,
  headers : ArrayView[(String, String)],
  body : Bytes?,
  connect_timeout_ms : Int,
  read_timeout_ms : Int,
) -> HttpURLConnection raise @JniRuntime.JniError {
  let parsed = URL::new(url)
  let raw_conn = parsed.open_connection()
  let conn = match HttpURLConnection::cast(raw_conn) {
    Some(c) => c
    None => raise @JniRuntime.Missing
  }
  errdefer conn.disconnect()
  conn.set_connect_timeout(connect_timeout_ms)
  @JniRuntime.check_jni()
  conn.set_read_timeout(read_timeout_ms)
  @JniRuntime.check_jni()
  conn.set_instance_follow_redirects(true)
  conn.set_request_method(method_)
  for pair in headers {
    conn.set_request_property(pair.0, pair.1)
    @JniRuntime.check_jni()
  }
  match body {
    Some(payload) => {
      conn.set_do_output(true)
      @JniRuntime.check_jni()
      let os = conn.output_stream()
      errdefer {
        os.close() catch {
          _ => ()
        }
      }
      if payload.length() > 0 {
        let arr = match @JniRuntime.JByteArray::from_bytes(payload) {
          Some(b) => b
          None => raise @JniRuntime.Missing
        }
        os.write(arr)
        os.flush()
      }
      os.close()
    }
    None => ()
  }
  conn
}

///|
fn read_response_headers(
  conn : HttpURLConnection,
) -> Array[(String, String)] raise @JniRuntime.JniError {
  let resp_headers : Array[(String, String)] = []
  let mut idx = 0
  while true {
    let key = conn.get_header_field_key(idx)
    let val = conn.get_header_field_int(idx)
    @JniRuntime.check_jni()
    if key is None && val is None {
      break
    }
    match key {
      Some(k) => resp_headers.push((k, val.unwrap_or("")))
      None => ()
    }
    idx = idx + 1
  }
  resp_headers
}

///|
/// Execute an HTTP/HTTPS request through Android's `java.net.HttpURLConnection`
/// (which dispatches `https://` URLs through `javax.net.ssl.HttpsURLConnection`
/// backed by OS-native Conscrypt/BoringSSL TLS).
///
/// Returns `(status_code, response_headers, response_body)`.
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn http_request_bytes(
  url : String,
  method_? : String = "GET",
  headers? : ArrayView[(String, String)] = [],
  body? : Bytes? = None,
) -> (Int, Array[(String, String)], Bytes) raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let conn = prepare_http_connection(url, method_, headers, body, 30000, 30000)
  defer conn.disconnect()
  let status = conn.response_code()
  let resp_headers = read_response_headers(conn)
  let resp_body = if status >= 400 {
    match conn.error_stream() {
      Some(es) => read_stream_all_bytes(es)
      None => b""
    }
  } else {
    read_stream_all_bytes(conn.input_stream())
  }
  (status, resp_headers, resp_body)
}

///|
/// Streaming HTTP/HTTPS response handle backed by `java.net.HttpURLConnection`
/// (`InputStream` chunked reads, suitable for Server-Sent Events / SSE with
/// `read_timeout_ms = 0`).
pub struct HttpStream {
  priv conn : HttpURLConnection
  priv stream : @JavaIo.InputStream?
  priv status : Int
  priv ctype : String?
  priv resp_headers : Array[(String, String)]
  priv mut closed : Bool
}

///|
/// Open a streaming HTTP/HTTPS request through `java.net.HttpURLConnection`.
/// Pass `read_timeout_ms = 0` (the default) for long-lived streams such as SSE.
///
/// Callers must call `close()` when finished (e.g. `defer stream.close()`).
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn open_http_stream(
  url : String,
  method_? : String = "GET",
  headers? : ArrayView[(String, String)] = [],
  body? : Bytes? = None,
  connect_timeout_ms? : Int = 30000,
  read_timeout_ms? : Int = 0,
) -> HttpStream raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let conn = prepare_http_connection(
    url, method_, headers, body, connect_timeout_ms, read_timeout_ms,
  )
  errdefer conn.disconnect()
  let status = conn.response_code()
  let resp_headers = read_response_headers(conn)
  let ctype = conn.content_type()
  @JniRuntime.check_jni()
  let stream : @JavaIo.InputStream? = if status >= 400 {
    conn.error_stream()
  } else {
    Some(conn.input_stream())
  }
  { conn, stream, status, ctype, resp_headers, closed: false }
}

///|
/// HTTP status code of the opened stream response.
pub fn HttpStream::status_code(self : HttpStream) -> Int {
  self.status
}

///|
/// `Content-Type` header of the opened stream response, if present.
pub fn HttpStream::content_type(self : HttpStream) -> String? {
  self.ctype
}

///|
/// Response headers of the opened stream response.
pub fn HttpStream::headers(self : HttpStream) -> Array[(String, String)] {
  self.resp_headers.copy()
}

///|
/// Read up to `max_bytes` from the response stream. Returns `b""` on EOF or after `close()`.
pub fn HttpStream::read_chunk(
  self : HttpStream,
  max_bytes? : Int = 65536,
) -> Bytes raise @JniRuntime.JniError {
  if self.closed || max_bytes <= 0 {
    return b""
  }
  let stream = match self.stream {
    Some(s) => s
    None => return b""
  }
  let buf = match @JniRuntime.JByteArray::make(max_bytes) {
    Some(b) => b
    None => raise @JniRuntime.Missing
  }
  let n = stream.read_array_byte(buf)
  if n < 0 {
    return b""
  }
  if n == max_bytes {
    return buf.to_bytes()
  }
  Bytes::makei(n, fn(i) { buf[i] })
}

///|
/// Close the underlying `InputStream` and disconnect the `HttpURLConnection`.
pub fn HttpStream::close(self : HttpStream) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  match self.stream {
    Some(s) =>
      s.close() catch {
        _ => ()
      }
    None => ()
  }
  self.conn.disconnect()
}
