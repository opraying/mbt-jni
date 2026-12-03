///|
/// - **Overlay**: raii-async

///|
/// Close any `IsCloseable` resource, ignoring any `JniError` / `IOException`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[T : IsCloseable] close_quietly(resource : T) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  resource.as_closeable().close() catch {
    _ => ()
  }
}

///|
/// Flush any `IsFlushable` resource, ignoring any `JniError` / `IOException`.
/// Safe no-op on non-Android hosts without a JVM.
pub fn[T : IsFlushable] flush_quietly(resource : T) -> Unit {
  if !@JniRuntime.is_android() {
    return
  }
  resource.as_flushable().flush() catch {
    _ => ()
  }
}

///|
/// Run `body` with `resource` and guarantee `close_quietly(resource)` via
/// `defer` on both normal return and error unwind.
pub fn[T : IsCloseable, R] with_closeable(
  resource : T,
  body : (T) -> R raise?,
) -> R raise? {
  defer close_quietly(resource)
  body(resource)
}

///|
/// Open a `FileInputStream` for `path`, pass it to `body`, and always close
/// the stream on return or error.
pub fn[R] with_file_input(
  path : String,
  body : (FileInputStream) -> R raise?,
) -> R raise {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stream = FileInputStream::new_string(path)
  defer close_quietly(stream)
  body(stream)
}

///|
/// Open a `FileOutputStream` for `path` (truncating unless `append` is `true`),
/// pass it to `body`, and always close the stream on return or error.
pub fn[R] with_file_output(
  path : String,
  append~ : Bool = false,
  body : (FileOutputStream) -> R raise?,
) -> R raise {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stream = FileOutputStream::new_string_bool(path, append)
  defer close_quietly(stream)
  body(stream)
}

///|
/// Copy all remaining bytes from `src` to `dst` using a single reusable
/// `JByteArray` staging buffer of `buffer_size` bytes (default 8192).
/// Works on all API levels (no API 33 `InputStream.transferTo` requirement).
pub fn[S : IsInputStream, D : IsOutputStream] copy_stream(
  src : S,
  dst : D,
  buffer_size~ : Int32 = 8192,
) -> Int64 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let cap = if buffer_size <= 0 { 8192 } else { buffer_size }
  let jbuf = match @JniRuntime.JByteArray::make(cap) {
    Some(a) => a
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let in_s = src.as_input_stream()
  let out_s = dst.as_output_stream()
  let mut total = 0L
  while true {
    let n = in_s.read_array_byte_int_int(jbuf, 0, cap)
    if n <= 0 {
      break
    }
    out_s.write_int_int(jbuf, 0, n)
    total = total + n.to_int64()
  }
  total
}

///|
/// Read all remaining bytes from `stream` into MoonBit `Bytes`.
/// Works on all API levels (no API 33 `InputStream.readAllBytes` requirement).
pub fn[T : IsInputStream] read_stream_bytes(
  stream : T,
  chunk_size~ : Int32 = 8192,
) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let baos = ByteArrayOutputStream::new()
  ignore(copy_stream(stream, baos, buffer_size=chunk_size))
  baos.to_byte_array().to_bytes_checked()
}

///|
/// Write a `BytesView` directly into `stream` without an intermediate copy of
/// the MoonBit slice.
pub fn[T : IsOutputStream] write_stream_bytes(
  stream : T,
  data : BytesView,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if data.length() == 0 {
    return
  }
  let jbuf = @JniRuntime.JByteArray::of_bytes(data)
  stream.as_output_stream().write_int_int(jbuf, 0, data.length())
}

///|
/// Read the entire contents of the file at `path` into MoonBit `Bytes`.
pub fn read_file_bytes(path : String) -> Bytes raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let fis = FileInputStream::new_string(path)
  defer close_quietly(fis)
  read_stream_bytes(fis)
}

///|
/// Write `data` to the file at `path` (truncating unless `append` is `true`),
/// flushing and closing the underlying `FileOutputStream`.
pub fn write_file_bytes(
  path : String,
  data : BytesView,
  append~ : Bool = false,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let fos = FileOutputStream::new_string_bool(path, append)
  defer close_quietly(fos)
  write_stream_bytes(fos, data)
  fos.flush()
}

///|
/// Read the entire UTF-8 text contents of the file at `path`.
pub fn read_file_text(path : String) -> String raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let fis = FileInputStream::new_string(path)
  defer close_quietly(fis)
  let baos = ByteArrayOutputStream::new()
  ignore(copy_stream(fis, baos))
  baos.to_string_string("UTF-8")
}

///|
/// Write UTF-8 `text` to the file at `path` (truncating unless `append` is
/// `true`), flushing and closing the underlying writer.
pub fn write_file_text(
  path : String,
  text : String,
  append~ : Bool = false,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let fos = FileOutputStream::new_string_bool(path, append)
  defer close_quietly(fos)
  let writer = OutputStreamWriter::new_string(fos, "UTF-8")
  defer close_quietly(writer)
  writer.write(text)
  writer.flush()
}

///|
/// Read all remaining lines from a `BufferedReader` until EOF.
pub fn[T : IsBufferedReader] read_lines(
  reader : T,
) -> Array[String] raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let br = reader.as_buffered_reader()
  let out : Array[String] = []
  while true {
    match br.read_line() {
      Some(line) => out.push(line)
      None => break
    }
  }
  out
}

///|
/// Construct a child `File` resolving `name` beneath `self`.
pub fn File::child(
  self : File,
  name : String,
) -> File raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let child = File::new_file_string(Some(self), name)
  @JniRuntime.check_jni()
  child
}

///|
/// Ensure `self` exists as a directory, creating parent directories as needed.
/// Returns `true` when `self` already exists as a directory or `mkdirs()` succeeds.
pub fn File::ensure_dir(self : File) -> Bool raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if self.is_directory() {
    @JniRuntime.check_jni()
    return true
  }
  let ok = self.mkdirs()
  @JniRuntime.check_jni()
  ok || self.is_directory()
}
