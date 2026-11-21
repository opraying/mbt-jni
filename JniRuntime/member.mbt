///|
/// A resolved class plus method id. Generated code calls this, not `JNIEnv`.
/// A missing class or method aborts. `cls` is `None` only while an
/// unchecked exception is short-circuiting the rest of this native call.
pub struct Member {
  cls : JObject?
  mid : JMethod
  live : Bool
}

priv struct ClassEntry {
  owner : Bytes
  cls : JObject
}

let class_cache : @ref.Ref[Array[ClassEntry]] = @ref.Ref([])

///|
/// One global class ref per owner. Scanned only when a `MemberCell` resolves.
fn class_of(owner : Bytes) -> JObject? {
  for entry in class_cache.val {
    if entry.owner == owner {
      return Some(entry.cls)
    }
  }
  match find_class(owner) {
    None => None
    Some(cls) => {
      class_cache.val.push({ owner, cls })
      Some(cls)
    }
  }
}

///|
extern "C" fn jni_lookup_miss() -> Int32 = "jni_lookup_miss"

///|
#borrow(kind, owner, name, sig)
extern "C" fn jni_abort_member(
  kind : Bytes,
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
) -> Unit = "jni_abort_member"

///|
#borrow(owner, name, sig)
extern "C" fn jni_member_available(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Int,
) -> Int32 = "jni_member_available"

///|
/// First successful call resolves `FindClass` + `GetMethodID`.
pub fn lookup_member(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> Member {
  match class_of(owner) {
    None => { cls: None, mid: jni_null_method(), live: false }
    Some(cls) => {
      let mid = if is_static {
        get_static_method(cls, name, sig)
      } else {
        get_method(cls, name, sig)
      }
      if jni_method_is_null(mid) != 0 {
        if jni_lookup_miss() != 0 {
          jni_abort_member(b"method", owner, name, sig)
        }
        { cls: None, mid: jni_null_method(), live: false }
      } else {
        { cls: Some(cls), mid, live: true }
      }
    }
  }
}

///|
/// False when this class or method is absent. Does not abort.
/// For optional API levels; a missing required member still aborts in `member`.
pub fn member_available(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> Bool {
  let flag = if is_static { 1 } else { 0 }
  jni_member_available(owner, name, sig, flag) != 0
}

///|
pub fn Member::invoke_void(self : Member, recv : JObject, args : Args) -> Unit {
  if !self.live {
    return
  }
  call_void(recv, self.mid, args)
}

///|
pub fn Member::invoke_obj(self : Member, recv : JObject, args : Args) -> JObject? {
  if !self.live {
    return None
  }
  call_obj(recv, self.mid, args)
}

///|
pub fn Member::invoke_i32(self : Member, recv : JObject, args : Args) -> Int {
  if !self.live {
    return 0
  }
  call_i32(recv, self.mid, args)
}

///|
pub fn Member::invoke_i64(self : Member, recv : JObject, args : Args) -> Int64 {
  if !self.live {
    return 0L
  }
  call_i64(recv, self.mid, args)
}

///|
pub fn Member::invoke_f32(self : Member, recv : JObject, args : Args) -> Float {
  if !self.live {
    return 0.0
  }
  call_f32(recv, self.mid, args)
}

///|
pub fn Member::invoke_f64(self : Member, recv : JObject, args : Args) -> Double {
  if !self.live {
    return 0.0
  }
  call_f64(recv, self.mid, args)
}

///|
fn Member::static_class(self : Member) -> JObject? {
  if !self.live {
    None
  } else {
    self.cls
  }
}

///|
pub fn Member::invoke_static_void(self : Member, args : Args) -> Unit {
  match self.static_class() {
    None => ()
    Some(cls) => call_static_void(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_static_obj(self : Member, args : Args) -> JObject? {
  match self.static_class() {
    None => None
    Some(cls) => call_static_obj(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_static_i32(self : Member, args : Args) -> Int {
  match self.static_class() {
    None => 0
    Some(cls) => call_static_i32(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_static_i64(self : Member, args : Args) -> Int64 {
  match self.static_class() {
    None => 0L
    Some(cls) => call_static_i64(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_static_f32(self : Member, args : Args) -> Float {
  match self.static_class() {
    None => 0.0
    Some(cls) => call_static_f32(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_static_f64(self : Member, args : Args) -> Double {
  match self.static_class() {
    None => 0.0
    Some(cls) => call_static_f64(cls, self.mid, args)
  }
}

///|
pub fn Member::invoke_new(self : Member, args : Args) -> JObject? {
  match self.static_class() {
    None => None
    Some(cls) => new_object(cls, self.mid, args)
  }
}

///|
/// One resolved method id. Generated code keeps one of these per method.
/// cls and mid are written once. Later calls read them; they do not
/// scan `class_cache` and they do not allocate a pair.
pub struct MemberCell {
  owner : Bytes
  name : Bytes
  sig : Bytes
  is_static : Bool
  ready : @ref.Ref[Bool]
  cls_obj : @ref.Ref[JObject]
  cls : @ref.Ref[JHandle]
  mid : @ref.Ref[JMethod]
  depth : @ref.Ref[Int]
  buf : @ref.Ref[Args?]
}

///|
pub fn MemberCell::make(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> MemberCell {
  {
    owner,
    name,
    sig,
    is_static,
    ready: @ref.Ref(false),
    cls_obj: @ref.Ref(jni_null_object()),
    cls: @ref.Ref(jni_handle(jni_null_object())),
    mid: @ref.Ref(jni_null_method()),
    depth: @ref.Ref(0),
    buf: @ref.Ref(None),
  }
}

///|
/// The outer call reuses `buf`. A reentrant call allocates its own
/// `Args` so the outer slots stay intact, then `release_args` unwinds.
pub fn MemberCell::borrow_args(self : MemberCell, n : Int) -> Args {
  if n == 0 {
    return Args::make(0)
  }
  let depth = self.depth.val
  self.depth.val = depth + 1
  if depth != 0 {
    return Args::make(n)
  }
  match self.buf.val {
    Some(args) =>
      if args.length() == n {
        args
      } else {
        let fresh = Args::make(n)
        self.buf.val = Some(fresh)
        fresh
      }
    None => {
      let fresh = Args::make(n)
      self.buf.val = Some(fresh)
      fresh
    }
  }
}

///|
pub fn MemberCell::release_args(self : MemberCell) -> Unit {
  if self.depth.val > 0 {
    self.depth.val = self.depth.val - 1
  }
}

///|
fn MemberCell::ensure(self : MemberCell) -> Unit {
  if self.ready.val {
    return
  }
  match lookup_member(self.owner, self.name, self.sig, self.is_static) {
    { cls: Some(cls), mid, live: true } => {
      self.cls_obj.val = cls
      self.cls.val = jni_handle(cls)
      self.mid.val = mid
      self.ready.val = true
    }
    _ => ()
  }
}

///|
extern "C" fn jni_null_object() -> JObject = "jni_null_object"

///|
pub fn MemberCell::invoke_void(self : MemberCell, recv : JObject, args : Args) -> Unit {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_void(recv, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_obj(self : MemberCell, recv : JObject, args : Args) -> JObject? {
  if !self.ready.val {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj(recv, self.mid.val, args.n, args.slots))
}

///|
pub fn MemberCell::invoke_i32(self : MemberCell, recv : JObject, args : Args) -> Int {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_i32(recv, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_i64(self : MemberCell, recv : JObject, args : Args) -> Int64 {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_i64(recv, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_f32(self : MemberCell, recv : JObject, args : Args) -> Float {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_f32(recv, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_f64(self : MemberCell, recv : JObject, args : Args) -> Double {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_f64(recv, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_static_void(self : MemberCell, args : Args) -> Unit {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_void(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_static_obj(self : MemberCell, args : Args) -> JObject? {
  if !self.ready.val {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_static_obj(self.cls.val, self.mid.val, args.n, args.slots))
}

///|
/// The return is a local ref. Call this only inside `with_local_frame`.
/// It does not call `NewGlobalRef`.
pub fn MemberCell::invoke_static_local(self : MemberCell, args : Args) -> JLocal {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_local(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
#borrow(cls, mid, slots)
extern "C" fn jni_invoke_static_local(
  cls : JHandle,
  mid : JMethod,
  n : Int,
  slots : FixedArray[Int64],
) -> JLocal = "jni_invoke_static_local"

///|
pub fn MemberCell::invoke_static_i32(self : MemberCell, args : Args) -> Int {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_i32(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_static_f32(self : MemberCell, args : Args) -> Float {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_f32(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_static_f64(self : MemberCell, args : Args) -> Double {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_f64(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_static_i64(self : MemberCell, args : Args) -> Int64 {
  if !self.ready.val {
    self.ensure()
  }
  jni_invoke_static_i64(self.cls.val, self.mid.val, args.n, args.slots)
}

///|
pub fn MemberCell::invoke_new(self : MemberCell, args : Args) -> JObject? {
  if !self.ready.val {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_new(self.cls.val, self.mid.val, args.n, args.slots))
}
