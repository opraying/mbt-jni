///|
/// - **Overlay**: sum-view

///|
/// Algebraic view over an `org.json.JSONObject` / `org.json.JSONArray` entry.
#derive(Eq, Debug)
pub(all) enum JsonView {
  Null
  Bool(Bool)
  Int(Int64)
  Number(Double)
  String(String)
  Array(JSONArray)
  Object(JSONObject)
}

///|
pub impl Show for JsonView with fn output(self, logger) {
  match self {
    Null => logger.write_string("Null")
    Bool(v) => logger.write_string("Bool(" + v.to_string() + ")")
    Int(v) => logger.write_string("Int(" + v.to_string() + ")")
    Number(v) => logger.write_string("Number(" + v.to_string() + ")")
    String(s) => logger.write_string("String(" + s + ")")
    Array(a) => logger.write_string("Array(" + a.to_string() + ")")
    Object(o) => logger.write_string("Object(" + o.to_string() + ")")
  }
}

///|
pub extend JsonView with Eq::{equal, not_equal}

///|
pub extend JsonView with Debug::{to_repr}

///|
pub extend JsonView with Show::{output, to_string}

///|
fn classify_json_object(obj : @JavaLang.Object?) -> JsonView {
  match obj {
    None => JsonView::Null
    Some(v) => {
      if v.equals(Some(JSONObject::get_null())) {
        return JsonView::Null
      }
      match JSONObject::cast(v) {
        Some(o) => return JsonView::Object(o)
        None => ()
      }
      match JSONArray::cast(v) {
        Some(a) => return JsonView::Array(a)
        None => ()
      }
      match @JavaLang.JString::cast(v) {
        Some(s) => return JsonView::String(s.to_string())
        None => ()
      }
      match @JavaLang.Boolean::cast(v) {
        Some(b) => return JsonView::Bool(b.boolean_value())
        None => ()
      }
      match @JavaLang.Integer::cast(v) {
        Some(i) => return JsonView::Int(i.long_value())
        None => ()
      }
      match @JavaLang.Long::cast(v) {
        Some(l) => return JsonView::Int(l.long_value())
        None => ()
      }
      match @JavaLang.Number::cast(v) {
        Some(n) => return JsonView::Number(n.double_value())
        None => ()
      }
      JsonView::String(v.to_string())
    }
  }
}

///|
/// Return `Some(JsonView)` when `key` is present, or `None` when absent.
pub fn JSONObject::get_view(
  self : JSONObject,
  key : String,
) -> JsonView? raise @JniRuntime.JniError {
  if !self.has(Some(key)) {
    return None
  }
  if self.is_null(Some(key)) {
    return Some(JsonView::Null)
  }
  let raw = self.get(key)
  Some(classify_json_object(Some(raw)))
}

///|
/// Return the typed `JsonView` at `index` in this `JSONArray`.
pub fn JSONArray::get_view(
  self : JSONArray,
  index : Int32,
) -> JsonView raise @JniRuntime.JniError {
  if self.is_null(index) {
    return JsonView::Null
  }
  let raw = self.get(index)
  classify_json_object(raw)
}

///|
/// Non-throwing optional `String` getter; returns `None` when absent, null, or non-string.
pub fn JSONObject::opt_string_val(self : JSONObject, key : String) -> String? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  match self.opt(Some(key)) {
    Some(v) =>
      match @JavaLang.JString::cast(v) {
        Some(s) => Some(s.to_string())
        None => None
      }
    None => None
  }
}

///|
/// Non-throwing optional `Int` getter; returns `None` when absent, null, or non-numeric.
pub fn JSONObject::opt_int_val(self : JSONObject, key : String) -> Int32? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  match self.opt(Some(key)) {
    Some(v) =>
      match @JavaLang.Number::cast(v) {
        Some(n) => Some(n.int_value())
        None => None
      }
    None => None
  }
}

///|
/// Non-throwing optional `Int64` getter; returns `None` when absent, null, or non-numeric.
pub fn JSONObject::opt_long_val(self : JSONObject, key : String) -> Int64? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  match self.opt(Some(key)) {
    Some(v) =>
      match @JavaLang.Number::cast(v) {
        Some(n) => Some(n.long_value())
        None => None
      }
    None => None
  }
}

///|
/// Non-throwing optional `Double` getter; returns `None` when absent, null, or non-numeric.
pub fn JSONObject::opt_double_val(self : JSONObject, key : String) -> Double? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  match self.opt(Some(key)) {
    Some(v) =>
      match @JavaLang.Number::cast(v) {
        Some(n) => Some(n.double_value())
        None => None
      }
    None => None
  }
}

///|
/// Non-throwing optional `Bool` getter; returns `None` when absent, null, or non-boolean.
pub fn JSONObject::opt_bool_val(self : JSONObject, key : String) -> Bool? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  match self.opt(Some(key)) {
    Some(v) =>
      match @JavaLang.Boolean::cast(v) {
        Some(b) => Some(b.boolean_value())
        None => None
      }
    None => None
  }
}

///|
/// Non-throwing optional `JSONObject` getter; returns `None` when absent, null, or wrong type.
pub fn JSONObject::opt_object(self : JSONObject, key : String) -> JSONObject? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  self.opt_json_object(Some(key))
}

///|
/// Non-throwing optional `JSONArray` getter; returns `None` when absent, null, or wrong type.
pub fn JSONObject::opt_array(self : JSONObject, key : String) -> JSONArray? {
  if !self.has(Some(key)) || self.is_null(Some(key)) {
    return None
  }
  self.opt_json_array(Some(key))
}

///|
/// Iterate over all keys present in this `JSONObject`.
pub fn JSONObject::keys_iter(self : JSONObject) -> Iter[String] {
  match self.names() {
    None => Iter::empty()
    Some(arr) => {
      let keys : Array[String] = []
      let n = arr.length()
      for i in 0..<n {
        match arr.opt_string(i) {
          Some(k) => keys.push(k)
          None => ()
        }
      }
      keys.iter()
    }
  }
}

///|
/// Iterate over every element of this `JSONArray` as a `JsonView`.
pub fn JSONArray::iter_views(self : JSONArray) -> Iter[JsonView] {
  let n = self.length()
  let out : Array[JsonView] = Array(capacity=n)
  for i in 0..<n {
    if self.is_null(i) {
      out.push(JsonView::Null)
    } else {
      out.push(classify_json_object(self.opt(i)))
    }
  }
  out.iter()
}

///|
/// Tagged builder input for `JSONObject::from_entries`.
#derive(Eq, Debug)
pub(all) enum JsonInput {
  Null
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Str(String)
  Arr(JSONArray)
  Obj(JSONObject)
}

///|
pub extend JsonInput with Eq::{equal, not_equal}

///|
pub extend JsonInput with Debug::{to_repr}

///|
/// Values convertible to `JsonInput` for `JSONObject::of`.
pub(open) trait ToJsonValue {
  fn to_json_value(Self) -> JsonInput
}

///|
pub impl ToJsonValue for JsonInput with fn to_json_value(self) {
  self
}

///|
pub extend JsonInput with ToJsonValue::{to_json_value}

///|
pub impl ToJsonValue for Bool with fn to_json_value(self) {
  JsonInput::Bool(self)
}

///|
pub impl ToJsonValue for Int32 with fn to_json_value(self) {
  JsonInput::Int(self.to_int64())
}

///|
pub impl ToJsonValue for Int64 with fn to_json_value(self) {
  JsonInput::Int(self)
}

///|
pub impl ToJsonValue for Double with fn to_json_value(self) {
  JsonInput::Float(self)
}

///|
pub impl ToJsonValue for String with fn to_json_value(self) {
  JsonInput::Str(self)
}

///|
pub impl ToJsonValue for JSONArray with fn to_json_value(self) {
  JsonInput::Arr(self)
}

///|
pub extend JSONArray with ToJsonValue::{to_json_value}

///|
pub impl ToJsonValue for JSONObject with fn to_json_value(self) {
  JsonInput::Obj(self)
}

///|
pub extend JSONObject with ToJsonValue::{to_json_value}

///|
pub impl ToJsonValue for JsonView with fn to_json_value(self) {
  match self {
    Null => JsonInput::Null
    Bool(v) => JsonInput::Bool(v)
    Int(v) => JsonInput::Int(v)
    Number(v) => JsonInput::Float(v)
    String(v) => JsonInput::Str(v)
    Array(v) => JsonInput::Arr(v)
    Object(v) => JsonInput::Obj(v)
  }
}

///|
pub extend JsonView with ToJsonValue::{to_json_value}

///|
/// Construct a `JSONObject` from tagged `(key, JsonInput)` pairs.
pub fn JSONObject::from_entries(
  entries : ArrayView[(String, JsonInput)],
) -> JSONObject raise @JniRuntime.JniError {
  let obj = JSONObject::new()
  for pair in entries {
    let k = pair.0
    match pair.1 {
      Null => ignore(obj.put(k, Some(JSONObject::get_null())))
      Bool(v) => ignore(obj.put_bool(k, v))
      Int(v) => ignore(obj.put_long(k, v))
      Float(v) => ignore(obj.put_double(k, v))
      Str(v) => ignore(obj.put(k, Some(@JavaLang.JString::new_string(v))))
      Arr(v) => ignore(obj.put(k, Some(v)))
      Obj(v) => ignore(obj.put(k, Some(v)))
    }
  }
  obj
}

///|
/// Construct a `JSONObject` from `(key, T : ToJsonValue)` pairs.
pub fn[T : ToJsonValue] JSONObject::of(
  entries : ArrayView[(String, T)],
) -> JSONObject raise @JniRuntime.JniError {
  let converted = Array::makei(entries.length(), fn(i) {
    (entries[i].0, entries[i].1.to_json_value())
  })
  JSONObject::from_entries(converted[:])
}
