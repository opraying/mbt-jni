///|
/// - **Overlay**: builder-values

///|
/// Typed entry for `Bundle::of`.
pub(all) enum BundleValue {
  Bool(Bool)
  Byte(Byte)
  Char(UInt16)
  Short(Int16)
  Int(Int32)
  Long(Int64)
  Float(Float)
  Double(Double)
  Str(String)
  Bytes(Bytes)
  BundleVal(Bundle)
  Ints(Array[Int32])
  Strings(Array[String])
}

///|
/// Construct an Android `Bundle` populated from typed `(key, BundleValue)` pairs.
pub fn Bundle::of(
  entries : ArrayView[(String, BundleValue)],
) -> Bundle raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let bundle = Bundle::new()
  for pair in entries {
    let k = Some(pair.0)
    match pair.1 {
      Bool(v) => bundle.put_boolean(k, v)
      Byte(v) => bundle.put_byte(k, v)
      Char(v) => bundle.put_char(k, v)
      Short(v) => bundle.put_short(k, v)
      Int(v) => bundle.put_int(k, v)
      Long(v) => bundle.put_long(k, v)
      Float(v) => bundle.put_float(k, v)
      Double(v) => bundle.put_double(k, v)
      Str(v) => bundle.put_string(k, Some(v))
      Bytes(v) =>
        bundle.put_byte_array(k, Some(@JniRuntime.JByteArray::of_bytes(v[:])))
      BundleVal(v) => bundle.put_bundle(k, Some(v))
      Ints(v) => bundle.put_int_array(k, Some(@JniRuntime.JIntArray::of(v[:])))
      Strings(v) => {
        let list : @JavaUtil.ArrayList[@JavaLang.JString] = @JavaUtil.ArrayList::new()
        for s in v {
          ignore(list.add(@JavaLang.JString::new_string(s)))
        }
        bundle.put_string_array_list(k, Some(list))
      }
    }
  }
  @JniRuntime.check_jni()
  bundle
}
