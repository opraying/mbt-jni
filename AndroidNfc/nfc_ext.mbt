///|
/// - **Overlay**: builder-values

///|
/// Return `true` when Android reports a default NFC adapter for `ctx`
/// (`NfcAdapter.getDefaultAdapter(ctx) != null`).
///
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : @AndroidContent.IsContext] is_nfc_supported(ctx : C) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  NfcAdapter::get_default_adapter(ctx) is Some(_)
}

///|
/// Return `true` when the device has NFC hardware and the default adapter is
/// currently enabled (`NfcAdapter.isEnabled()`).
///
/// Returns `false` safely on non-Android hosts without a JVM.
pub fn[C : @AndroidContent.IsContext] is_nfc_enabled(ctx : C) -> Bool {
  if !@JniRuntime.is_android() {
    return false
  }
  match NfcAdapter::get_default_adapter(ctx) {
    Some(adapter) => adapter.is_enabled()
    None => false
  }
}

///|
/// Create a well-known URI `NdefRecord` from `uri` via
/// `NdefRecord.createUri(String)`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a
/// JVM, or a Java exception / `@JniRuntime.Missing` if creation fails.
pub fn make_uri_ndef_record(
  uri : String,
) -> NdefRecord raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  match NdefRecord::create_uri_string(uri) {
    Some(record) => {
      @JniRuntime.check_jni()
      record
    }
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
}

///|
/// Create a UTF-8 Text `NdefRecord` for BCP-47 language code `lang` and payload
/// `text` via `NdefRecord.createTextRecord(String, String)`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a
/// JVM, or a Java exception / `@JniRuntime.Missing` if creation fails.
pub fn make_text_ndef_record(
  lang : String,
  text : String,
) -> NdefRecord raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  match NdefRecord::create_text_record(lang, text) {
    Some(record) => {
      @JniRuntime.check_jni()
      record
    }
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
}

///|
/// Build an `NdefMessage` containing `records` via
/// `new NdefMessage(NdefRecord[])`.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a
/// JVM, or a Java exception / `@JniRuntime.Missing` if construction fails.
pub fn make_ndef_message(
  records : ArrayView[NdefRecord],
) -> NdefMessage raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let elems : Array[NdefRecord?] = Array(capacity=records.length())
  for record in records {
    elems.push(Some(record))
  }
  let arr : @JniRuntime.JObjectArray[NdefRecord] = match
    @JniRuntime.JObjectArray::from_array(elems[:]) {
    Some(a) => a
    None => {
      @JniRuntime.check_jni()
      raise @JniRuntime.Missing
    }
  }
  let msg = NdefMessage::new_array_ndef_record(arr)
  @JniRuntime.check_jni()
  msg
}
