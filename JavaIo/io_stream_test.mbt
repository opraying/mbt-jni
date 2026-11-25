///|
async test "BinaryInputStream and BinaryOutputStream compile and guard host safely" {
  let nil = @JniRuntime.null_object()
  let raw_in = @JavaIo.InputStream::from_jobject(nil)
  let bais = @JavaIo.ByteArrayInputStream::from_jobject(nil)
  let raw_out = @JavaIo.OutputStream::from_jobject(nil)
  let baos = @JavaIo.ByteArrayOutputStream::from_jobject(nil)

  let reader = @JavaIo.BinaryInputStream::new(raw_in)
  let sub_reader = @JavaIo.BinaryInputStream::new(bais)
  let writer = @JavaIo.BinaryOutputStream::new(raw_out)
  let sub_writer = @JavaIo.BinaryOutputStream::new(baos)

  assert_true(physical_equal(reader.stream().as_jobject(), raw_in.as_jobject()))
  assert_true(
    physical_equal(sub_reader.stream().as_jobject(), bais.as_jobject()),
  )
  assert_true(
    physical_equal(writer.stream().as_jobject(), raw_out.as_jobject()),
  )
  assert_true(
    physical_equal(sub_writer.stream().as_jobject(), baos.as_jobject()),
  )

  // Verify `&@io.BinaryReader` and `&@io.BinaryWriter` trait object coercion.
  let _r_obj : &@io.BinaryReader = reader
  let _w_obj : &@io.BinaryWriter = writer

  if @JniRuntime.is_android() {
    return
  }

  // Empty writes return without hitting JNI.
  writer.write(b"")

  let mut read_err = false
  ignore(reader.read()) catch {
    @io.ReaderError::TransportError(err, ..) =>
      match err {
        @JniRuntime.JniError::Exception(_) as je =>
          read_err = je.is_unavailable()
        _ => ()
      }
    _ => ()
  }
  assert_true(read_err)

  let mut write_err = false
  writer.write(b"hello") catch {
    @io.WriterError::TransportError(err, ..) =>
      match err {
        @JniRuntime.JniError::Exception(_) as je =>
          write_err = je.is_unavailable()
        _ => ()
      }
    @io.WriterError::.. => ()
  }
  assert_true(write_err)

  let mut flush_err = false
  writer.flush_partial_data() catch {
    @JniRuntime.JniError::Exception(_) as je => flush_err = je.is_unavailable()
    _ => ()
  }
  assert_true(flush_err)

  let mut close_in_err = false
  reader.close() catch {
    je => close_in_err = je.is_unavailable()
  }
  assert_true(close_in_err)

  let mut close_out_err = false
  writer.close() catch {
    je => close_out_err = je.is_unavailable()
  }
  assert_true(close_out_err)
}

///|
async test "BinaryInputStream and BinaryOutputStream round-trip on Android" {
  if !@JniHarness.on_device() {
    return
  }
  let baos = @JavaIo.ByteArrayOutputStream::new()
  let writer = @JavaIo.BinaryOutputStream::new(baos)
  writer.write(b"hello ")
  writer.write(b"world!")
  writer.flush_partial_data()
  writer.close()

  let jbytes = baos.to_byte_array()
  assert_eq(jbytes.to_bytes(), b"hello world!")

  let bais = @JavaIo.ByteArrayInputStream::new(jbytes)
  let reader = @JavaIo.BinaryInputStream::new(bais)
  assert_eq(reader.read_exactly(6), b"hello ")
  assert_eq(reader.read_all(), b"world!")
  assert_true(reader.read() is None)
  reader.close()
}
