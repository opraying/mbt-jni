///|
/// A resolved class plus method id. Generated code calls this, not `JNIEnv`.
/// A missing class or method aborts. `cls` is `None` only while an
/// unchecked exception is short-circuiting the rest of this native call.
pub struct Member {
  cls : JObject?
  mid : JMethod
  live : Bool
}

///|
/// One global class ref per owner (JNI internal name). Hashed, so resolving a
/// `MemberCell` costs O(1) however many classes are already cached.
let class_cache : Map[Bytes, JObject] = Map([])

///|
/// Cached `find_class`. Only reached on a `MemberCell`/`Member` miss.
/// Re-checks `class_cache` after `find_class` (which releases the GIL) so
/// concurrent cold init never evicts a live `JObject` whose `JHandle` is cached.
fn class_of(owner : Bytes) -> JObject? {
  match class_cache.get(owner) {
    Some(cls) => Some(cls)
    None =>
      match find_class(owner) {
        None => None
        Some(cls) =>
          match class_cache.get(owner) {
            Some(existing) => Some(existing)
            None => {
              class_cache.set(owner, cls)
              Some(cls)
            }
          }
      }
  }
}

///|
/// Cached `FindClass` for `owner` (slash-separated JNI internal name).
/// Used for `CallNonvirtual*MethodA` super dispatch and manual reflection.
pub fn cached_class(owner : Bytes) -> JObject? {
  class_of(owner)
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
  is_static : Int32,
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
    None => { cls: None, mid: jni_null_method(), live: false, }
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
        { cls: None, mid: jni_null_method(), live: false, }
      } else {
        { cls: Some(cls), mid, live: true, }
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
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_void(self : Member, recv : JObject, args : Args) -> Unit {
  if !self.live {
    return
  }
  call_void(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_obj(
  self : Member,
  recv : JObject,
  args : Args,
) -> JObject? {
  if !self.live {
    return None
  }
  call_obj(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_bool(self : Member, recv : JObject, args : Args) -> Bool {
  if !self.live {
    return false
  }
  call_bool(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_byte(self : Member, recv : JObject, args : Args) -> Byte {
  if !self.live {
    return b'\x00'
  }
  call_byte(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_char(
  self : Member,
  recv : JObject,
  args : Args,
) -> UInt16 {
  if !self.live {
    return (0 : UInt16)
  }
  call_char(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_i16(self : Member, recv : JObject, args : Args) -> Int16 {
  if !self.live {
    return Int16::from_int(0)
  }
  call_i16(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_i32(self : Member, recv : JObject, args : Args) -> Int32 {
  if !self.live {
    return 0
  }
  call_i32(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_i64(self : Member, recv : JObject, args : Args) -> Int64 {
  if !self.live {
    return 0L
  }
  call_i64(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_f32(self : Member, recv : JObject, args : Args) -> Float {
  if !self.live {
    return 0.0
  }
  call_f32(recv, self.mid, args)
}

///|
/// Calls the method on `recv`. Returns the zero value (or `None`) when the member is absent.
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
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_void(self : Member, args : Args) -> Unit {
  match self.static_class() {
    None => ()
    Some(cls) => call_static_void(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_obj(self : Member, args : Args) -> JObject? {
  match self.static_class() {
    None => None
    Some(cls) => call_static_obj(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_bool(self : Member, args : Args) -> Bool {
  match self.static_class() {
    None => false
    Some(cls) => call_static_bool(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_byte(self : Member, args : Args) -> Byte {
  match self.static_class() {
    None => b'\x00'
    Some(cls) => call_static_byte(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_char(self : Member, args : Args) -> UInt16 {
  match self.static_class() {
    None => (0 : UInt16)
    Some(cls) => call_static_char(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_i16(self : Member, args : Args) -> Int16 {
  match self.static_class() {
    None => Int16::from_int(0)
    Some(cls) => call_static_i16(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_i32(self : Member, args : Args) -> Int32 {
  match self.static_class() {
    None => 0
    Some(cls) => call_static_i32(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_i64(self : Member, args : Args) -> Int64 {
  match self.static_class() {
    None => 0L
    Some(cls) => call_static_i64(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_f32(self : Member, args : Args) -> Float {
  match self.static_class() {
    None => 0.0
    Some(cls) => call_static_f32(cls, self.mid, args)
  }
}

///|
/// Calls the static method. Returns the zero value (or `None`) when the member is absent.
pub fn Member::invoke_static_f64(self : Member, args : Args) -> Double {
  match self.static_class() {
    None => 0.0
    Some(cls) => call_static_f64(cls, self.mid, args)
  }
}

///|
/// Calls the constructor. `None` when the member is absent.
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
  mut ready : Bool
  mut cls_obj : JObject
  mut cls : JHandle
  mut mid : JMethod
  mut depth : Int32
  mut buf : Args?
}

///|
/// A method cell that resolves on first use. A missing method aborts with its owner, name and signature.
pub fn MemberCell::make(
  owner : Bytes,
  name : Bytes,
  sig : Bytes,
  is_static : Bool,
) -> MemberCell {
  let empty = null_object()
  {
    owner,
    name,
    sig,
    is_static,
    ready: false,
    cls_obj: empty,
    cls: jni_handle(empty),
    mid: jni_null_method(),
    depth: 0,
    buf: None,
  }
}

///|
/// The outer call reuses `buf`. A reentrant call allocates its own
/// `Args` so the outer slots stay intact, then `release_args` unwinds.
pub fn MemberCell::borrow_args(self : MemberCell, n : Int32) -> Args {
  if n == 0 {
    return Args::make(0)
  }
  let depth = self.depth
  self.depth = depth + 1
  if depth != 0 {
    return Args::make(n)
  }
  match self.buf {
    Some(args) =>
      if args.length() == n {
        args
      } else {
        let fresh = Args::make(n)
        self.buf = Some(fresh)
        fresh
      }
    None => {
      let fresh = Args::make(n)
      self.buf = Some(fresh)
      fresh
    }
  }
}

///|
/// Ends the scope opened by `borrow_args`.
pub fn MemberCell::release_args(self : MemberCell) -> Unit {
  if self.depth > 0 {
    self.depth = self.depth - 1
    if self.depth == 0 {
      match self.buf {
        Some(args) => args.drop_locals()
        None => ()
      }
    }
  }
}

///|
fn MemberCell::ensure(self : MemberCell) -> Unit {
  if self.ready {
    return
  }
  match lookup_member(self.owner, self.name, self.sig, self.is_static) {
    { cls: Some(cls), mid, live: true, } => {
      self.cls_obj = cls
      self.cls = jni_handle(cls)
      self.mid = mid
      self.ready = true
    }
    _ => ()
  }
}

///|
extern "C" fn jni_null_object() -> JObject = "jni_null_object"

///|
/// Resolves the method id on first use, then `CallVoidMethodA` on `recv`.
pub fn MemberCell::invoke_void(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void(recv, self.mid, args.n, args.slots)
}

///|
/// Resolves the method id on first use, then `CallObjectMethodA` on `recv`.
pub fn MemberCell::invoke_obj(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj(recv, self.mid, args.n, args.slots))
}

///|
/// Resolves the method id on first use, then `CallBooleanMethodA` on `recv`.
pub fn MemberCell::invoke_bool(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_bool(recv, self.mid, args.n, args.slots) != 0
}

///|
/// Resolves the method id on first use, then `CallByteMethodA` on `recv`.
pub fn MemberCell::invoke_byte(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Byte {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_byte(recv, self.mid, args.n, args.slots).to_byte()
}

///|
/// Resolves the method id on first use, then `CallCharMethodA` on `recv`.
pub fn MemberCell::invoke_char(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_char(recv, self.mid, args.n, args.slots).to_uint16()
}

///|
/// Resolves the method id on first use, then `CallShortMethodA` on `recv`.
pub fn MemberCell::invoke_i16(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Int16 {
  if !self.ready {
    self.ensure()
  }
  Int16::from_int(jni_invoke_i16(recv, self.mid, args.n, args.slots))
}

///|
/// Resolves the method id on first use, then `CallIntMethodA` on `recv`.
pub fn MemberCell::invoke_i32(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32(recv, self.mid, args.n, args.slots)
}

///|
/// Resolves the method id on first use, then `CallLongMethodA` on `recv`.
pub fn MemberCell::invoke_i64(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i64(recv, self.mid, args.n, args.slots)
}

///|
/// Resolves the method id on first use, then `CallFloatMethodA` on `recv`.
pub fn MemberCell::invoke_f32(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Float {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f32(recv, self.mid, args.n, args.slots)
}

///|
/// Resolves the method id on first use, then `CallDoubleMethodA` on `recv`.
pub fn MemberCell::invoke_f64(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> Double {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f64(recv, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and method id on first use, then `CallStaticVoidMethodA`.
pub fn MemberCell::invoke_static_void(self : MemberCell, args : Args) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_void(self.cls, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and method id on first use, then `CallStaticObjectMethodA`.
pub fn MemberCell::invoke_static_obj(
  self : MemberCell,
  args : Args,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_static_obj(self.cls, self.mid, args.n, args.slots))
}

///|
#borrow(recv, mid, slots)
extern "C" fn jni_invoke_obj_bits(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> UInt64 = "jni_invoke_obj_bits"

///|
#borrow(cls, mid, slots)
extern "C" fn jni_invoke_static_obj_bits(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> UInt64 = "jni_invoke_static_obj_bits"

///|
extern "C" fn jni_local_take_string(bits : UInt64) -> String = "jni_local_take_string"

///|
/// `CallObjectMethodA` for a method that returns `java.lang.String`: the
/// result is copied out of a local ref, with no global ref or `JObject`.
/// `None` for a Java null or a stashed exception. Generated bindings use it
/// for every `String` return (BUILD.md "Runtime overhead").
pub fn MemberCell::invoke_string(
  self : MemberCell,
  recv : JObject,
  args : Args,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits(recv, self.mid, args.n, args.slots)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
/// `invoke_string` for a static method.
pub fn MemberCell::invoke_static_string(
  self : MemberCell,
  args : Args,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_static_obj_bits(self.cls, self.mid, args.n, args.slots)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
/// The return is a local ref. Call this only inside `with_local_frame`.
/// It does not call `NewGlobalRef`.
pub fn MemberCell::invoke_static_local(
  self : MemberCell,
  args : Args,
) -> JLocal {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_local(self.cls, self.mid, args.n, args.slots)
}

///|
#borrow(cls, mid, slots)
extern "C" fn jni_invoke_static_local(
  cls : JHandle,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> JLocal = "jni_invoke_static_local"

///|
/// Resolves the class and method id on first use, then `CallStaticBooleanMethodA`.
pub fn MemberCell::invoke_static_bool(self : MemberCell, args : Args) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_bool(self.cls, self.mid, args.n, args.slots) != 0
}

///|
/// Resolves the class and method id on first use, then `CallStaticByteMethodA`.
pub fn MemberCell::invoke_static_byte(self : MemberCell, args : Args) -> Byte {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_byte(self.cls, self.mid, args.n, args.slots).to_byte()
}

///|
/// Resolves the class and method id on first use, then `CallStaticCharMethodA`.
pub fn MemberCell::invoke_static_char(self : MemberCell, args : Args) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_char(self.cls, self.mid, args.n, args.slots).to_uint16()
}

///|
/// Resolves the class and method id on first use, then `CallStaticShortMethodA`.
pub fn MemberCell::invoke_static_i16(self : MemberCell, args : Args) -> Int16 {
  if !self.ready {
    self.ensure()
  }
  Int16::from_int(jni_invoke_static_i16(self.cls, self.mid, args.n, args.slots))
}

///|
/// Resolves the class and method id on first use, then `CallStaticIntMethodA`.
pub fn MemberCell::invoke_static_i32(self : MemberCell, args : Args) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_i32(self.cls, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and method id on first use, then `CallStaticFloatMethodA`.
pub fn MemberCell::invoke_static_f32(self : MemberCell, args : Args) -> Float {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_f32(self.cls, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and method id on first use, then `CallStaticDoubleMethodA`.
pub fn MemberCell::invoke_static_f64(self : MemberCell, args : Args) -> Double {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_f64(self.cls, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and method id on first use, then `CallStaticLongMethodA`.
pub fn MemberCell::invoke_static_i64(self : MemberCell, args : Args) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_i64(self.cls, self.mid, args.n, args.slots)
}

///|
/// Resolves the class and constructor id on first use, then `NewObjectA`.
pub fn MemberCell::invoke_new(self : MemberCell, args : Args) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_new(self.cls, self.mid, args.n, args.slots))
}

///|
#borrow(recv, cls, mid, slots)
extern "C" fn jni_invoke_nonvirtual_obj_bits(
  recv : JObject,
  cls : JObject,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> UInt64 = "jni_invoke_nonvirtual_obj_bits"

///|
/// Resolves the method id on first use, then `CallNonvirtualVoidMethodA`.
pub fn MemberCell::invoke_nonvirtual_void(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_nonvirtual_void(recv, super_cls, self.mid, args.n, args.slots)
  keepalive(super_cls)
}

///|
/// Resolves the method id on first use, then `CallNonvirtualObjectMethodA`.
pub fn MemberCell::invoke_nonvirtual_obj(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  let out = adopt_if_ok(
    jni_invoke_nonvirtual_obj(recv, super_cls, self.mid, args.n, args.slots),
  )
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualBooleanMethodA`.
pub fn MemberCell::invoke_nonvirtual_bool(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_bool(
      recv,
      super_cls,
      self.mid,
      args.n,
      args.slots,
    ) !=
    0
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualByteMethodA`.
pub fn MemberCell::invoke_nonvirtual_byte(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Byte {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_byte(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  ).to_byte()
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualCharMethodA`.
pub fn MemberCell::invoke_nonvirtual_char(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_char(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  ).to_uint16()
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualShortMethodA`.
pub fn MemberCell::invoke_nonvirtual_i16(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Int16 {
  if !self.ready {
    self.ensure()
  }
  let out = Int16::from_int(
    jni_invoke_nonvirtual_i16(recv, super_cls, self.mid, args.n, args.slots),
  )
  keepalive(super_cls)
  out
}

///|
/// Alias for `invoke_nonvirtual_i16`.
pub fn MemberCell::invoke_nonvirtual_short(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Int16 {
  self.invoke_nonvirtual_i16(recv, super_cls, args)
}

///|
/// Resolves the method id on first use, then `CallNonvirtualIntMethodA`.
pub fn MemberCell::invoke_nonvirtual_i32(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_i32(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  )
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualLongMethodA`.
pub fn MemberCell::invoke_nonvirtual_i64(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_i64(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  )
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualFloatMethodA`.
pub fn MemberCell::invoke_nonvirtual_f32(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Float {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_f32(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  )
  keepalive(super_cls)
  out
}

///|
/// Resolves the method id on first use, then `CallNonvirtualDoubleMethodA`.
pub fn MemberCell::invoke_nonvirtual_f64(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> Double {
  if !self.ready {
    self.ensure()
  }
  let out = jni_invoke_nonvirtual_f64(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  )
  keepalive(super_cls)
  out
}

///|
/// `CallNonvirtualObjectMethodA` returning a local `java.lang.String`.
pub fn MemberCell::invoke_nonvirtual_string(
  self : MemberCell,
  recv : JObject,
  super_cls : JObject,
  args : Args,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_nonvirtual_obj_bits(
    recv,
    super_cls,
    self.mid,
    args.n,
    args.slots,
  )
  keepalive(super_cls)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

// --- Direct 0-arg and 1-arg fast invokers (zero Args allocation) ---

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_0(recv : JObject, mid : JMethod) -> Unit = "jni_invoke_void_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_0(recv : JObject, mid : JMethod) -> NullableObject = "jni_invoke_obj_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_bits_0(recv : JObject, mid : JMethod) -> UInt64 = "jni_invoke_obj_bits_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_bool_0(recv : JObject, mid : JMethod) -> Int32 = "jni_invoke_bool_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_byte_0(recv : JObject, mid : JMethod) -> Int32 = "jni_invoke_byte_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_char_0(recv : JObject, mid : JMethod) -> Int32 = "jni_invoke_char_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i16_0(recv : JObject, mid : JMethod) -> Int32 = "jni_invoke_i16_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i32_0(recv : JObject, mid : JMethod) -> Int32 = "jni_invoke_i32_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i64_0(recv : JObject, mid : JMethod) -> Int64 = "jni_invoke_i64_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_f32_0(recv : JObject, mid : JMethod) -> Float = "jni_invoke_f32_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_f64_0(recv : JObject, mid : JMethod) -> Double = "jni_invoke_f64_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_void_0(cls : JHandle, mid : JMethod) -> Unit = "jni_invoke_static_void_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_obj_0(
  cls : JHandle,
  mid : JMethod,
) -> NullableObject = "jni_invoke_static_obj_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_obj_bits_0(
  cls : JHandle,
  mid : JMethod,
) -> UInt64 = "jni_invoke_static_obj_bits_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_bool_0(cls : JHandle, mid : JMethod) -> Int32 = "jni_invoke_static_bool_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_byte_0(cls : JHandle, mid : JMethod) -> Int32 = "jni_invoke_static_byte_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_char_0(cls : JHandle, mid : JMethod) -> Int32 = "jni_invoke_static_char_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_i16_0(cls : JHandle, mid : JMethod) -> Int32 = "jni_invoke_static_i16_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_i32_0(cls : JHandle, mid : JMethod) -> Int32 = "jni_invoke_static_i32_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_i64_0(cls : JHandle, mid : JMethod) -> Int64 = "jni_invoke_static_i64_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_f32_0(cls : JHandle, mid : JMethod) -> Float = "jni_invoke_static_f32_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_f64_0(cls : JHandle, mid : JMethod) -> Double = "jni_invoke_static_f64_0"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_new_0(cls : JHandle, mid : JMethod) -> NullableObject = "jni_invoke_new_0"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Unit = "jni_invoke_void_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_i64(
  recv : JObject,
  mid : JMethod,
  a0 : Int64,
) -> Unit = "jni_invoke_void_i64"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_f32(
  recv : JObject,
  mid : JMethod,
  a0 : Float,
) -> Unit = "jni_invoke_void_f32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_f64(
  recv : JObject,
  mid : JMethod,
  a0 : Double,
) -> Unit = "jni_invoke_void_f64"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_bool(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Unit = "jni_invoke_void_bool"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_void_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> Unit = "jni_invoke_void_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> NullableObject = "jni_invoke_obj_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_i64(
  recv : JObject,
  mid : JMethod,
  a0 : Int64,
) -> NullableObject = "jni_invoke_obj_i64"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_obj_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> NullableObject = "jni_invoke_obj_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_bits_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> UInt64 = "jni_invoke_obj_bits_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_obj_bits_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> UInt64 = "jni_invoke_obj_bits_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_bool_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Int32 = "jni_invoke_bool_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_bool_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> Int32 = "jni_invoke_bool_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Int32 = "jni_invoke_i32_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_i32_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> Int32 = "jni_invoke_i32_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i64_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Int64 = "jni_invoke_i64_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_i64_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
) -> Int64 = "jni_invoke_i64_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_f32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Float = "jni_invoke_f32_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_f64_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Double = "jni_invoke_f64_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_char_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
) -> Int32 = "jni_invoke_char_i32"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_new_i32(
  cls : JHandle,
  mid : JMethod,
  a0 : Int32,
) -> NullableObject = "jni_invoke_new_i32"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_new_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> NullableObject = "jni_invoke_new_obj"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_void_i32(
  cls : JHandle,
  mid : JMethod,
  a0 : Int32,
) -> Unit = "jni_invoke_static_void_i32"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_static_void_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> Unit = "jni_invoke_static_void_obj"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_obj_i32(
  cls : JHandle,
  mid : JMethod,
  a0 : Int32,
) -> NullableObject = "jni_invoke_static_obj_i32"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_static_obj_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> NullableObject = "jni_invoke_static_obj_obj"

///|
#borrow(cls, mid)
extern "C" fn jni_invoke_static_obj_bits_i32(
  cls : JHandle,
  mid : JMethod,
  a0 : Int32,
) -> UInt64 = "jni_invoke_static_obj_bits_i32"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_static_obj_bits_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> UInt64 = "jni_invoke_static_obj_bits_obj"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_static_bool_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> Int32 = "jni_invoke_static_bool_obj"

///|
#borrow(cls, mid, a0)
extern "C" fn jni_invoke_static_i32_obj(
  cls : JHandle,
  mid : JMethod,
  a0 : JObject,
) -> Int32 = "jni_invoke_static_i32_obj"

///|
pub fn MemberCell::invoke_void_0(self : MemberCell, recv : JObject) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_0(recv, self.mid)
}

///|
pub fn MemberCell::invoke_obj_0(self : MemberCell, recv : JObject) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_0(recv, self.mid))
}

///|
pub fn MemberCell::invoke_string_0(
  self : MemberCell,
  recv : JObject,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits_0(recv, self.mid)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_bool_0(self : MemberCell, recv : JObject) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_bool_0(recv, self.mid) != 0
}

///|
pub fn MemberCell::invoke_byte_0(self : MemberCell, recv : JObject) -> Byte {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_byte_0(recv, self.mid).to_byte()
}

///|
pub fn MemberCell::invoke_char_0(self : MemberCell, recv : JObject) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_char_0(recv, self.mid).to_uint16()
}

///|
pub fn MemberCell::invoke_i16_0(self : MemberCell, recv : JObject) -> Int16 {
  if !self.ready {
    self.ensure()
  }
  Int16::from_int(jni_invoke_i16_0(recv, self.mid))
}

///|
pub fn MemberCell::invoke_i32_0(self : MemberCell, recv : JObject) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32_0(recv, self.mid)
}

///|
pub fn MemberCell::invoke_i64_0(self : MemberCell, recv : JObject) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i64_0(recv, self.mid)
}

///|
pub fn MemberCell::invoke_f32_0(self : MemberCell, recv : JObject) -> Float {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f32_0(recv, self.mid)
}

///|
pub fn MemberCell::invoke_f64_0(self : MemberCell, recv : JObject) -> Double {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f64_0(recv, self.mid)
}

///|
pub fn MemberCell::invoke_static_void_0(self : MemberCell) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_void_0(self.cls, self.mid)
}

///|
pub fn MemberCell::invoke_static_obj_0(self : MemberCell) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_static_obj_0(self.cls, self.mid))
}

///|
pub fn MemberCell::invoke_static_string_0(self : MemberCell) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_static_obj_bits_0(self.cls, self.mid)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_static_bool_0(self : MemberCell) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_bool_0(self.cls, self.mid) != 0
}

///|
pub fn MemberCell::invoke_static_byte_0(self : MemberCell) -> Byte {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_byte_0(self.cls, self.mid).to_byte()
}

///|
pub fn MemberCell::invoke_static_char_0(self : MemberCell) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_char_0(self.cls, self.mid).to_uint16()
}

///|
pub fn MemberCell::invoke_static_i16_0(self : MemberCell) -> Int16 {
  if !self.ready {
    self.ensure()
  }
  Int16::from_int(jni_invoke_static_i16_0(self.cls, self.mid))
}

///|
pub fn MemberCell::invoke_static_i32_0(self : MemberCell) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_i32_0(self.cls, self.mid)
}

///|
pub fn MemberCell::invoke_static_i64_0(self : MemberCell) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_i64_0(self.cls, self.mid)
}

///|
pub fn MemberCell::invoke_static_f32_0(self : MemberCell) -> Float {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_f32_0(self.cls, self.mid)
}

///|
pub fn MemberCell::invoke_static_f64_0(self : MemberCell) -> Double {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_f64_0(self.cls, self.mid)
}

///|
pub fn MemberCell::invoke_new_0(self : MemberCell) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_new_0(self.cls, self.mid))
}

///|
pub fn MemberCell::invoke_void_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_void_i64(
  self : MemberCell,
  recv : JObject,
  a0 : Int64,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i64(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_void_f32(
  self : MemberCell,
  recv : JObject,
  a0 : Float,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_f32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_void_f64(
  self : MemberCell,
  recv : JObject,
  a0 : Double,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_f64(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_void_bool(
  self : MemberCell,
  recv : JObject,
  a0 : Bool,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_bool(recv, self.mid, if a0 { 1 } else { 0 })
}

///|
pub fn MemberCell::invoke_void_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_obj(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_obj_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_i32(recv, self.mid, a0))
}

///|
pub fn MemberCell::invoke_obj_i64(
  self : MemberCell,
  recv : JObject,
  a0 : Int64,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_i64(recv, self.mid, a0))
}

///|
pub fn MemberCell::invoke_obj_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_obj(recv, self.mid, a0))
}

///|
pub fn MemberCell::invoke_string_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits_i32(recv, self.mid, a0)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_string_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits_obj(recv, self.mid, a0)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_bool_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_bool_i32(recv, self.mid, a0) != 0
}

///|
pub fn MemberCell::invoke_bool_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_bool_obj(recv, self.mid, a0) != 0
}

///|
pub fn MemberCell::invoke_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32_i32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_i32_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32_obj(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_i64_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i64_i32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_i64_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
) -> Int64 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i64_obj(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_f32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Float {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f32_i32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_f64_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> Double {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_f64_i32(recv, self.mid, a0)
}

///|
pub fn MemberCell::invoke_char_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
) -> UInt16 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_char_i32(recv, self.mid, a0).to_uint16()
}

///|
pub fn MemberCell::invoke_new_i32(self : MemberCell, a0 : Int32) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_new_i32(self.cls, self.mid, a0))
}

///|
pub fn MemberCell::invoke_new_obj(self : MemberCell, a0 : JObject) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_new_obj(self.cls, self.mid, a0))
}

///|
pub fn MemberCell::invoke_static_void_i32(
  self : MemberCell,
  a0 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_void_i32(self.cls, self.mid, a0)
}

///|
pub fn MemberCell::invoke_static_void_obj(
  self : MemberCell,
  a0 : JObject,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_void_obj(self.cls, self.mid, a0)
}

///|
pub fn MemberCell::invoke_static_obj_i32(
  self : MemberCell,
  a0 : Int32,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_static_obj_i32(self.cls, self.mid, a0))
}

///|
pub fn MemberCell::invoke_static_obj_obj(
  self : MemberCell,
  a0 : JObject,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_static_obj_obj(self.cls, self.mid, a0))
}

///|
pub fn MemberCell::invoke_static_string_i32(
  self : MemberCell,
  a0 : Int32,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_static_obj_bits_i32(self.cls, self.mid, a0)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_static_string_obj(
  self : MemberCell,
  a0 : JObject,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_static_obj_bits_obj(self.cls, self.mid, a0)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
pub fn MemberCell::invoke_static_bool_obj(
  self : MemberCell,
  a0 : JObject,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_bool_obj(self.cls, self.mid, a0) != 0
}

///|
pub fn MemberCell::invoke_static_i32_obj(
  self : MemberCell,
  a0 : JObject,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_static_i32_obj(self.cls, self.mid, a0)
}

// --- Direct 2..5-arg fast invokers (zero Args / FixedArray allocation) ---

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Int32,
) -> Unit = "jni_invoke_void_i32_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_i32_f32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Float,
) -> Unit = "jni_invoke_void_i32_f32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_f32_f32(
  recv : JObject,
  mid : JMethod,
  a0 : Float,
  a1 : Float,
) -> Unit = "jni_invoke_void_f32_f32"

///|
#borrow(recv, mid, a1)
extern "C" fn jni_invoke_void_i32_obj(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : JObject,
) -> Unit = "jni_invoke_void_i32_obj"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_void_obj_i32(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : Int32,
) -> Unit = "jni_invoke_void_obj_i32"

///|
#borrow(recv, mid, a0, a1)
extern "C" fn jni_invoke_void_obj_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : JObject,
) -> Unit = "jni_invoke_void_obj_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_i32_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Int32,
) -> Int32 = "jni_invoke_i32_i32_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_i32_obj_i32(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : Int32,
) -> Int32 = "jni_invoke_i32_obj_i32"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_bool_obj_bool(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : Int32,
) -> Int32 = "jni_invoke_bool_obj_bool"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Int32,
) -> NullableObject = "jni_invoke_obj_i32_i32"

///|
#borrow(recv, mid, a1)
extern "C" fn jni_invoke_obj_i32_obj(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : JObject,
) -> NullableObject = "jni_invoke_obj_i32_obj"

///|
#borrow(recv, mid, a0, a1)
extern "C" fn jni_invoke_obj_obj_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : JObject,
) -> NullableObject = "jni_invoke_obj_obj_obj"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_obj_bits_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Int32,
) -> UInt64 = "jni_invoke_obj_bits_i32_i32"

///|
#borrow(recv, mid, a0, a1)
extern "C" fn jni_invoke_obj_bits_obj_obj(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : JObject,
) -> UInt64 = "jni_invoke_obj_bits_obj_obj"

///|
#borrow(recv, mid, a0)
extern "C" fn jni_invoke_void_obj_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : JObject,
  a1 : Int32,
  a2 : Int32,
) -> Unit = "jni_invoke_void_obj_i32_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_i32_i32_i32_i32(
  recv : JObject,
  mid : JMethod,
  a0 : Int32,
  a1 : Int32,
  a2 : Int32,
  a3 : Int32,
) -> Unit = "jni_invoke_void_i32_i32_i32_i32"

///|
#borrow(recv, mid)
extern "C" fn jni_invoke_void_f32_f32_f32_f32(
  recv : JObject,
  mid : JMethod,
  a0 : Float,
  a1 : Float,
  a2 : Float,
  a3 : Float,
) -> Unit = "jni_invoke_void_f32_f32_f32_f32"

///|
#borrow(recv, mid, a4)
extern "C" fn jni_invoke_void_f32_f32_f32_f32_obj(
  recv : JObject,
  mid : JMethod,
  a0 : Float,
  a1 : Float,
  a2 : Float,
  a3 : Float,
  a4 : JObject,
) -> Unit = "jni_invoke_void_f32_f32_f32_f32_obj"

///|
/// Direct 2-arg `(II)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i32_i32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(IF)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_i32_f32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Float,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i32_f32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(FF)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_f32_f32(
  self : MemberCell,
  recv : JObject,
  a0 : Float,
  a1 : Float,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_f32_f32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(IL)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_i32_obj(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : JObject,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i32_obj(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(LI)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_obj_i32(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_obj_i32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(LL)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_obj_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : JObject,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_obj_obj(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(II)I` invocation without `Args` allocation.
pub fn MemberCell::invoke_i32_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Int32,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32_i32_i32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(LI)I` invocation without `Args` allocation.
pub fn MemberCell::invoke_i32_obj_i32(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : Int32,
) -> Int32 {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_i32_obj_i32(recv, self.mid, a0, a1)
}

///|
/// Direct 2-arg `(LZ)Z` invocation without `Args` allocation.
pub fn MemberCell::invoke_bool_obj_bool(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : Bool,
) -> Bool {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_bool_obj_bool(recv, self.mid, a0, if a1 { 1 } else { 0 }) != 0
}

///|
/// Direct 2-arg `(II)L` invocation without `Args` allocation.
pub fn MemberCell::invoke_obj_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Int32,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_i32_i32(recv, self.mid, a0, a1))
}

///|
/// Direct 2-arg `(IL)L` invocation without `Args` allocation.
pub fn MemberCell::invoke_obj_i32_obj(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : JObject,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_i32_obj(recv, self.mid, a0, a1))
}

///|
/// Direct 2-arg `(LL)L` invocation without `Args` allocation.
pub fn MemberCell::invoke_obj_obj_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : JObject,
) -> JObject? {
  if !self.ready {
    self.ensure()
  }
  adopt_if_ok(jni_invoke_obj_obj_obj(recv, self.mid, a0, a1))
}

///|
/// Direct 2-arg `(II)Ljava/lang/String;` invocation without `Args` allocation.
pub fn MemberCell::invoke_string_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Int32,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits_i32_i32(recv, self.mid, a0, a1)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
/// Direct 2-arg `(LL)Ljava/lang/String;` invocation without `Args` allocation.
pub fn MemberCell::invoke_string_obj_obj(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : JObject,
) -> String? {
  if !self.ready {
    self.ensure()
  }
  let bits = jni_invoke_obj_bits_obj_obj(recv, self.mid, a0, a1)
  if bits == 0UL {
    None
  } else {
    Some(jni_local_take_string(bits))
  }
}

///|
/// Direct 3-arg `(LII)V` invocation without `Args` allocation.
pub fn MemberCell::invoke_void_obj_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : JObject,
  a1 : Int32,
  a2 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_obj_i32_i32(recv, self.mid, a0, a1, a2)
}

///|
/// Direct 4-arg `(IIII)V` invocation (`View.layout`, `setPadding`) without `Args` allocation.
pub fn MemberCell::invoke_void_i32_i32_i32_i32(
  self : MemberCell,
  recv : JObject,
  a0 : Int32,
  a1 : Int32,
  a2 : Int32,
  a3 : Int32,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_i32_i32_i32_i32(recv, self.mid, a0, a1, a2, a3)
}

///|
/// Direct 4-arg `(FFFF)V` invocation (`RectF.set`, `Canvas.clipRect`) without `Args` allocation.
pub fn MemberCell::invoke_void_f32_f32_f32_f32(
  self : MemberCell,
  recv : JObject,
  a0 : Float,
  a1 : Float,
  a2 : Float,
  a3 : Float,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_f32_f32_f32_f32(recv, self.mid, a0, a1, a2, a3)
}

///|
/// Direct 5-arg `(FFFFL)V` invocation (`Canvas.drawRect`, `drawLine`) without `Args` allocation.
pub fn MemberCell::invoke_void_f32_f32_f32_f32_obj(
  self : MemberCell,
  recv : JObject,
  a0 : Float,
  a1 : Float,
  a2 : Float,
  a3 : Float,
  a4 : JObject,
) -> Unit {
  if !self.ready {
    self.ensure()
  }
  jni_invoke_void_f32_f32_f32_f32_obj(recv, self.mid, a0, a1, a2, a3, a4)
}
