///|
/// - **Overlay**: builder-values

///|
priv enum Slot {
  Str(String, @ref.Ref[String])
  Int(String, @ref.Ref[Int32])
  Bool(String, @ref.Ref[Bool])
  Double(String, @ref.Ref[Double])
}

///|
let saved_slots : @ref.Ref[Array[Slot]] = @ref.Ref([])

///|
/// Saves `slot` under `key` in `onSaveInstanceState` and restores it before
/// the activity `on_create` callback. Call it once per slot, at init time.
pub fn saved_string(key : String, slot : @ref.Ref[String]) -> Unit {
  saved_slots.val.push(Str(key, slot))
}

///|
/// Saves `slot` under `key` in `onSaveInstanceState` and restores it before
/// the activity `on_create` callback. Call it once per slot, at init time.
pub fn saved_int(key : String, slot : @ref.Ref[Int32]) -> Unit {
  saved_slots.val.push(Int(key, slot))
}

///|
/// Saves `slot` under `key` in `onSaveInstanceState` and restores it before
/// the activity `on_create` callback. Call it once per slot, at init time.
pub fn saved_bool(key : String, slot : @ref.Ref[Bool]) -> Unit {
  saved_slots.val.push(Bool(key, slot))
}

///|
/// Saves `slot` under `key` in `onSaveInstanceState` and restores it before
/// the activity `on_create` callback. Call it once per slot, at init time.
pub fn saved_double(key : String, slot : @ref.Ref[Double]) -> Unit {
  saved_slots.val.push(Double(key, slot))
}

///|
fn persist(bundle : @JniRuntime.JObject) -> Unit {
  for slot in saved_slots.val {
    match slot {
      Str(key, slot) => @JniRuntime.bundle_put_string(bundle, key, slot.val)
      Int(key, slot) => @JniRuntime.bundle_put_int(bundle, key, slot.val)
      Bool(key, slot) => @JniRuntime.bundle_put_bool(bundle, key, slot.val)
      Double(key, slot) => @JniRuntime.bundle_put_double(bundle, key, slot.val)
    }
  }
}

///|
fn recall(bundle : @JniRuntime.JObject) -> Unit {
  for slot in saved_slots.val {
    match slot {
      Str(key, slot) =>
        if @JniRuntime.bundle_has(bundle, key) {
          slot.val = @JniRuntime.bundle_get_string(bundle, key)
        }
      Int(key, slot) =>
        if @JniRuntime.bundle_has(bundle, key) {
          slot.val = @JniRuntime.bundle_get_int(bundle, key)
        }
      Bool(key, slot) =>
        if @JniRuntime.bundle_has(bundle, key) {
          slot.val = @JniRuntime.bundle_get_bool(bundle, key)
        }
      Double(key, slot) =>
        if @JniRuntime.bundle_has(bundle, key) {
          slot.val = @JniRuntime.bundle_get_double(bundle, key)
        }
    }
  }
}

///|
fn init {
  @JniRuntime.set_state_hooks(persist, recall)
}
