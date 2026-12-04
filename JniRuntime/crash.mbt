///|
#borrow(utf8_path)
extern "C" fn jni_set_crash_log_path(utf8_path : Bytes, len : Int32) -> Unit = "jni_set_crash_log_path"

///|
#borrow(utf8_json)
extern "C" fn jni_write_java_crash(utf8_json : Bytes, len : Int32) -> Unit = "jni_write_java_crash"

///|
#borrow(utf8_path)
extern "C" fn jni_take_crash_report(utf8_path : Bytes, len : Int32) -> Bytes = "jni_take_crash_report"

///|
fn crash_utf8_encode(s : String) -> Bytes {
  let out : Array[Byte] = Array(capacity=s.length())
  for ch in s {
    let cp = ch.to_int()
    if cp <= 0x7F {
      out.push(cp.to_byte())
    } else if cp <= 0x7FF {
      out.push((0xC0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp <= 0xFFFF {
      out.push((0xE0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.push((0xF0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  Bytes::from_array(out[:])
}

///|
fn crash_utf8_decode_lossy(data : Bytes) -> String {
  let sb = StringBuilder()
  let n = data.length()
  let mut i = 0
  while i < n {
    let b0 = data[i].to_int() & 0xFF
    if b0 < 0x80 {
      sb.write_char(b0.unsafe_to_char())
      i += 1
    } else if (b0 & 0xE0) == 0xC0 && i + 1 < n {
      let b1 = data[i + 1].to_int() & 0x3F
      sb.write_char((((b0 & 0x1F) << 6) | b1).unsafe_to_char())
      i += 2
    } else if (b0 & 0xF0) == 0xE0 && i + 2 < n {
      let b1 = data[i + 1].to_int() & 0x3F
      let b2 = data[i + 2].to_int() & 0x3F
      sb.write_char((((b0 & 0x0F) << 12) | (b1 << 6) | b2).unsafe_to_char())
      i += 3
    } else if (b0 & 0xF8) == 0xF0 && i + 3 < n {
      let b1 = data[i + 1].to_int() & 0x3F
      let b2 = data[i + 2].to_int() & 0x3F
      let b3 = data[i + 3].to_int() & 0x3F
      sb.write_char(
        (((b0 & 0x07) << 18) | (b1 << 12) | (b2 << 6) | b3).unsafe_to_char(),
      )
      i += 4
    } else {
      sb.write_char('\u{FFFD}')
      i += 1
    }
  }
  sb.to_string()
}

///|
/// Configure the filesystem path (e.g. `<filesDir>/holt-crash/last_crash.json`)
/// where native panics (`__wrap_moonbit_panic`, `jni_abort_*`) and uncaught
/// Java exceptions (`MbtHandler`) persist structured JSON crash reports using
/// async-signal-safe I/O with ELF module-relative offsets (`lib+0x<offset>`).
pub fn set_crash_log_path(path : String) -> Unit {
  let raw = crash_utf8_encode(path)
  jni_set_crash_log_path(raw, raw.length())
}

///|
/// Persist a structured crash JSON payload to the configured `set_crash_log_path`
/// destination (used by Java `UncaughtExceptionHandler` and host diagnostics).
pub fn record_java_crash_json(json_utf8 : String) -> Unit {
  let raw = crash_utf8_encode(json_utf8)
  jni_write_java_crash(raw, raw.length())
}

///|
/// Read and delete a previously persisted crash report at `path`, returning
/// `None` if no crash file exists or it is empty. Safe on both Android and host.
pub fn take_last_crash_report(path : String) -> String? {
  let raw_path = crash_utf8_encode(path)
  let data = jni_take_crash_report(raw_path, raw_path.length())
  if data.length() == 0 {
    None
  } else {
    Some(crash_utf8_decode_lossy(data))
  }
}
