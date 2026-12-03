///|
/// - **Overlay**: stdlib-traits

///|
/// Async `@io.BinaryReader` adapter over a Java `java.io.InputStream`.
///
/// Each `raw_read_impl` call offloads `InputStream.read(byte[], int, int)` onto
/// a JVM-attached worker thread via `@JniRuntime.run_blocking`, suspending the
/// current coroutine via `CallBox`. A reusable `JByteArray` staging buffer is
/// kept across non-cancelled reads to avoid per-read Java array allocations.
pub struct BinaryInputStream {
  priv stream : InputStream
  priv ctrl : @io.BinaryReaderController
  priv mut read_buf : @JniRuntime.JByteArray?
  priv mut read_buf_cap : Int32
}

///|
/// Wrap any `IsInputStream` (for example `FileInputStream` or `ByteArrayInputStream`)
/// as an `@io.BinaryReader`.
pub fn[T : IsInputStream] BinaryInputStream::new(
  stream : T,
) -> BinaryInputStream {
  {
    stream: stream.as_input_stream(),
    ctrl: @io.BinaryReaderController(),
    read_buf: None,
    read_buf_cap: 0,
  }
}

///|
/// Return the underlying Java `InputStream`.
pub fn BinaryInputStream::stream(self : BinaryInputStream) -> InputStream {
  self.stream
}

///|
/// Close the underlying Java `InputStream` on a blocking worker thread.
pub async fn BinaryInputStream::close(
  self : BinaryInputStream,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stream = self.stream
  @JniRuntime.run_blocking(() => stream.close())
}

///|
pub impl @io.BinaryReader for BinaryInputStream

///|
impl @io.BinaryReaderImpl for BinaryInputStream with fn name(_self) {
  "JavaIo.BinaryInputStream"
}

///|
impl @io.BinaryReaderImpl for BinaryInputStream with fn get_controller(self) {
  self.ctrl
}

///|
impl @io.BinaryReaderImpl for BinaryInputStream with fn raw_read_impl(
  self,
  buf,
  offset~,
  max_len~,
) {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if max_len <= 0 {
    return 0
  }
  // Take ownership of any cached staging array across the suspension point so
  // coroutine cancellation never leaves an orphaned worker sharing `jbuf` with
  // a subsequent read.
  let (jbuf, cap) = match self.read_buf {
    Some(arr) if self.read_buf_cap >= max_len => {
      let c = self.read_buf_cap
      self.read_buf = None
      self.read_buf_cap = 0
      (arr, c)
    }
    _ => {
      self.read_buf = None
      self.read_buf_cap = 0
      let arr = match @JniRuntime.JByteArray::make(max_len) {
        Some(a) => a
        None => {
          @JniRuntime.check_jni()
          raise @JniRuntime.Missing
        }
      }
      (arr, max_len)
    }
  }
  let stream = self.stream
  let n = @JniRuntime.run_blocking(() => {
    stream.read_array_byte_int_int(jbuf, 0, max_len)
  })
  self.read_buf = Some(jbuf)
  self.read_buf_cap = cap
  if n <= 0 {
    // Java `InputStream.read(byte[], off, len)` returns -1 on EOF.
    return 0
  }
  let read_len = if n > max_len { max_len } else { n }
  jbuf.read_into_bytes(0, buf, dst_offset=offset, len=read_len)
}

///|
pub extend BinaryInputStream with @io.BinaryReader::{
  read_into,
  read,
  read_at_least,
  peek,
  peek_at_least,
  read_exactly,
  drop_exactly,
  peek_exactly,
  read_all,
  drop_all,
  read_until,
  peek_until,
}

///|
/// Async `@io.BinaryWriter` adapter over a Java `java.io.OutputStream`.
///
/// Each `raw_write_impl` call copies the `BytesView` slice into a reusable
/// staging `JByteArray` via `JByteArray::write_from_view` and executes
/// `OutputStream.write(byte[], int, int)` on a JVM-attached worker thread via
/// `@JniRuntime.run_blocking`.
pub struct BinaryOutputStream {
  priv stream : OutputStream
  priv ctrl : @io.BinaryWriterController
  priv mut write_buf : @JniRuntime.JByteArray?
  priv mut write_buf_cap : Int32
}

///|
/// Wrap any `IsOutputStream` (for example `FileOutputStream` or `ByteArrayOutputStream`)
/// as an `@io.BinaryWriter`.
pub fn[T : IsOutputStream] BinaryOutputStream::new(
  stream : T,
) -> BinaryOutputStream {
  {
    stream: stream.as_output_stream(),
    ctrl: @io.BinaryWriterController(),
    write_buf: None,
    write_buf_cap: 0,
  }
}

///|
/// Return the underlying Java `OutputStream`.
pub fn BinaryOutputStream::stream(self : BinaryOutputStream) -> OutputStream {
  self.stream
}

///|
/// Close the underlying Java `OutputStream` on a blocking worker thread.
pub async fn BinaryOutputStream::close(
  self : BinaryOutputStream,
) -> Unit raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stream = self.stream
  @JniRuntime.run_blocking(() => stream.close())
}

///|
pub impl @io.BinaryWriter for BinaryOutputStream

///|
impl @io.BinaryWriterImpl for BinaryOutputStream with fn name(_self) {
  "JavaIo.BinaryOutputStream"
}

///|
impl @io.BinaryWriterImpl for BinaryOutputStream with fn get_controller(self) {
  self.ctrl
}

///|
impl @io.BinaryWriterImpl for BinaryOutputStream with fn raw_write_impl(
  self,
  buf,
  offset~,
  len~,
) {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if len <= 0 {
    return 0
  }
  // Take ownership of any cached staging array across the suspension point so
  // coroutine cancellation never leaves an orphaned worker sharing `jbuf` with
  // a subsequent write.
  let (jbuf, cap) = match self.write_buf {
    Some(arr) if self.write_buf_cap >= len => {
      let c = self.write_buf_cap
      self.write_buf = None
      self.write_buf_cap = 0
      (arr, c)
    }
    _ => {
      self.write_buf = None
      self.write_buf_cap = 0
      let arr = match @JniRuntime.JByteArray::make(len) {
        Some(a) => a
        None => {
          @JniRuntime.check_jni()
          raise @JniRuntime.Missing
        }
      }
      (arr, len)
    }
  }
  let copied = jbuf.write_from_view(0, buf[offset:offset + len])
  @JniRuntime.check_jni()
  let write_len = if copied < len { copied } else { len }
  if write_len <= 0 {
    self.write_buf = Some(jbuf)
    self.write_buf_cap = cap
    return 0
  }
  let stream = self.stream
  @JniRuntime.run_blocking(() => stream.write_int_int(jbuf, 0, write_len))
  self.write_buf = Some(jbuf)
  self.write_buf_cap = cap
  write_len
}

///|
impl @io.BinaryWriterImpl for BinaryOutputStream with fn flush_partial_data(
  self,
) {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let stream = self.stream
  @JniRuntime.run_blocking(() => stream.flush())
}

///|
pub extend BinaryOutputStream with @io.BinaryWriter::{
  write,
  write_reader,
  flush_partial_data,
}
