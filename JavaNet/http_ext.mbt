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
/// Execute an HTTP/HTTPS request through Android's `java.net.HttpURLConnection`
/// (which dispatches `https://` URLs through `javax.net.ssl.HttpsURLConnection`
/// backed by OS-native Conscrypt/BoringSSL TLS).
///
/// Returns `(status_code, response_headers, response_body)`.
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn http_request_bytes(
  url : String,
  method_? : String = "GET",
  headers? : Array[(String, String)] = [],
  body? : Bytes? = None,
) -> (Int, Array[(String, String)], Bytes) raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let parsed = URL::new(url)
  let raw_conn = parsed.open_connection()
  let conn = match HttpURLConnection::cast(raw_conn) {
    Some(c) => c
    None => raise @JniRuntime.Missing
  }
  defer conn.disconnect()
  conn.set_connect_timeout(30000)
  conn.set_read_timeout(30000)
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
  let status = conn.response_code()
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
