///|
/// Core JNI escape-hatch primitives: Java object monitors, full `JLocal`
/// lifecycle and zero-GlobalRef calls/fields, JNI reflection & class hierarchy
/// helpers, raw allocation, explicit exception stashing, and in-memory DEX
/// loading (`dalvik.system.InMemoryDexClassLoader`).

// --- C FFI bindings ---

///|
#borrow(obj)
extern "C" fn jni_monitor_enter(obj : JObject) -> Int32 = "jni_monitor_enter"

///|
#borrow(obj)
extern "C" fn jni_monitor_exit(obj : JObject) -> Int32 = "jni_monitor_exit"

///|
extern "C" fn jni_ensure_local_capacity(capacity : Int32) -> Int32 = "jni_ensure_local_capacity"

///|
extern "C" fn jni_local_null() -> JLocal = "jni_local_null"

///|
extern "C" fn jni_local_is_null(local_ref : JLocal) -> Int32 = "jni_local_is_null"

///|
extern "C" fn jni_local_delete(local_ref : JLocal) -> Unit = "jni_local_delete"

///|
#borrow(obj)
extern "C" fn jni_local_from_jobject(obj : JObject) -> JLocal = "jni_local_from_jobject"

///|
#borrow(recv, mid, slots)
extern "C" fn jni_prim_call_local(
  recv : JObject,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> JLocal = "jni_prim_call_local"

///|
#borrow(cls, mid, slots)
extern "C" fn jni_prim_call_static_local(
  cls : JObject,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> JLocal = "jni_prim_call_static_local"

///|
#borrow(cls, mid, slots)
extern "C" fn jni_prim_new_object_local(
  cls : JObject,
  mid : JMethod,
  n : Int32,
  slots : FixedArray[Int64],
) -> JLocal = "jni_prim_new_object_local"

///|
#borrow(recv, fid)
extern "C" fn jni_prim_field_get_local(
  recv : JObject,
  fid : JField,
  is_static : Int32,
) -> JLocal = "jni_prim_field_get_local"

///|
#borrow(cls, fid)
extern "C" fn jni_prim_field_get_static_local(
  cls : JHandle,
  fid : JField,
  is_static : Int32,
) -> JLocal = "jni_prim_field_get_local"

///|
#borrow(obj)
extern "C" fn jni_object_ref_type(obj : JObject) -> Int32 = "jni_object_ref_type"

///|
#borrow(cls)
extern "C" fn jni_get_superclass(cls : JObject) -> NullableObject = "jni_get_superclass"

///|
#borrow(sub_cls, sup_cls)
extern "C" fn jni_is_assignable_from(
  sub_cls : JObject,
  sup_cls : JObject,
) -> Int32 = "jni_is_assignable_from"

///|
#borrow(obj, cls)
extern "C" fn jni_is_instance_of_class(obj : JObject, cls : JObject) -> Int32 = "jni_is_instance_of_class"

///|
#borrow(cls)
extern "C" fn jni_alloc_object(cls : JObject) -> NullableObject = "jni_alloc_object"

///|
#borrow(method_obj)
extern "C" fn jni_from_reflected_method(method_obj : JObject) -> JMethod = "jni_from_reflected_method"

///|
#borrow(cls, mid)
extern "C" fn jni_to_reflected_method(
  cls : JObject,
  mid : JMethod,
  is_static : Int32,
) -> NullableObject = "jni_to_reflected_method"

///|
#borrow(field_obj)
extern "C" fn jni_from_reflected_field(field_obj : JObject) -> JField = "jni_from_reflected_field"

///|
#borrow(cls, fid)
extern "C" fn jni_to_reflected_field(
  cls : JObject,
  fid : JField,
  is_static : Int32,
) -> NullableObject = "jni_to_reflected_field"

///|
#borrow(class_slash, message)
extern "C" fn jni_throw_new(class_slash : Bytes, message : String) -> Unit = "jni_throw_new"

///|
#borrow(throwable)
extern "C" fn jni_rethrow(throwable : JObject) -> Unit = "jni_rethrow"

///|
extern "C" fn jni_prim_app_loader() -> NullableObject = "jni_prim_app_loader"

// --- 1. Java Monitor ---

///|
/// Enters the Java object monitor on `obj` (`MonitorEnter`), invokes `f`, and
/// exits the monitor (`MonitorExit`) in a `defer` on both normal return and
/// raised errors. Releases the runtime GIL before blocking in `MonitorEnter`
/// to prevent GIL/monitor lock-order deadlocks.
/// Raises `JniError::unavailable()` on non-Android hosts.
pub fn[R] with_monitor(obj : JObject, f : () -> R raise?) -> R raise {
  if !is_android() {
    raise JniError::unavailable()
  }
  defer keepalive(obj)
  if jni_monitor_enter(obj) != 0 {
    check_jni()
    raise Missing
  }
  defer ignore(jni_monitor_exit(obj))
  f()
}

// --- 2. Local Reference Capacity & Full JLocal Lifecycle ---

///|
/// Ensures that at least `capacity` local references can be created in the
/// current thread (`EnsureLocalCapacity`).
/// Raises `JniError::unavailable()` on non-Android hosts, or `JniError` if the
/// JVM cannot reserve the requested capacity.
pub fn ensure_local_capacity(capacity : Int32) -> Unit raise JniError {
  if !is_android() {
    raise JniError::unavailable()
  }
  if capacity < 0 {
    raise Missing
  }
  if jni_ensure_local_capacity(capacity) != 0 {
    check_jni()
    raise Missing
  }
}

///|
/// True when `self` is a null JNI local reference.
pub fn JLocal::is_null(self : JLocal) -> Bool {
  jni_local_is_null(self) != 0
}

///|
/// Explicitly deletes this JNI local reference (`DeleteLocalRef`).
/// Safe to call on a null `JLocal`; do not use the handle afterward.
pub fn JLocal::delete(self : JLocal) -> Unit {
  jni_local_delete(self)
}

///|
/// Creates a new JNI local reference (`NewLocalRef`) from a global `JObject`.
/// Call inside `with_local_frame` or release explicitly with `JLocal::delete`.
/// Returns a null `JLocal` on non-Android hosts.
pub fn JLocal::from_jobject(obj : JObject) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  defer keepalive(obj)
  jni_local_from_jobject(obj)
}

///|
/// `CallObjectMethodA` returning a `JLocal` without creating a `NewGlobalRef`.
/// Call inside `with_local_frame` or release with `JLocal::delete`.
pub fn call_local(recv : JObject, mid : JMethod, args : Args) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  defer keepalive(recv)
  jni_prim_call_local(recv, mid, args.length(), args.slots())
}

///|
/// `CallStaticObjectMethodA` returning a `JLocal` without creating a `NewGlobalRef`.
/// Call inside `with_local_frame` or release with `JLocal::delete`.
pub fn call_static_local(cls : JObject, mid : JMethod, args : Args) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  defer keepalive(cls)
  jni_prim_call_static_local(cls, mid, args.length(), args.slots())
}

///|
/// `NewObjectA` returning a `JLocal` without creating a `NewGlobalRef`.
/// Call inside `with_local_frame` or release with `JLocal::delete`.
pub fn new_object_local(cls : JObject, mid : JMethod, args : Args) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  defer keepalive(cls)
  jni_prim_new_object_local(cls, mid, args.length(), args.slots())
}

///|
/// `GetObjectField` on `recv` returning a `JLocal` without creating a `NewGlobalRef`.
/// Call inside `with_local_frame` or release with `JLocal::delete`.
pub fn field_get_local(cell : FieldCell, recv : JObject) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  cell.ensure()
  defer keepalive(recv)
  jni_prim_field_get_local(recv, cell.fid, 0)
}

///|
/// `GetStaticObjectField` returning a `JLocal` without creating a `NewGlobalRef`.
/// Call inside `with_local_frame` or release with `JLocal::delete`.
pub fn field_get_static_local(cell : FieldCell) -> JLocal {
  if !is_android() {
    return jni_local_null()
  }
  cell.ensure()
  jni_prim_field_get_static_local(cell.cls, cell.fid, 1)
}

// --- 3. Reflection, Hierarchy, Raw Alloc & Exception Primitives ---

///|
/// `JNIInvalidRefType` (`0`): invalid or null JNI reference.
pub const REF_TYPE_INVALID : Int32 = 0

///|
/// `JNILocalRefType` (`1`): JNI local reference.
pub const REF_TYPE_LOCAL : Int32 = 1

///|
/// `JNIGlobalRefType` (`2`): JNI global reference.
pub const REF_TYPE_GLOBAL : Int32 = 2

///|
/// `JNIWeakGlobalRefType` (`3`): JNI weak global reference.
pub const REF_TYPE_WEAK_GLOBAL : Int32 = 3

///|
/// Returns the JNI reference kind of `obj` (`GetObjectRefType`):
/// `REF_TYPE_INVALID`, `REF_TYPE_LOCAL`, `REF_TYPE_GLOBAL`, or
/// `REF_TYPE_WEAK_GLOBAL`. Returns `REF_TYPE_INVALID` on host or null.
pub fn object_ref_type(obj : JObject) -> Int32 {
  if !is_android() {
    return REF_TYPE_INVALID
  }
  defer keepalive(obj)
  jni_object_ref_type(obj)
}

///|
/// Returns the direct superclass of Java class `cls` (`GetSuperclass`), or
/// `None` for `java.lang.Object`, interfaces, primitives, or on host.
pub fn get_superclass(cls : JObject) -> JObject? {
  if !is_android() {
    return None
  }
  defer keepalive(cls)
  adopt_object(jni_get_superclass(cls))
}

///|
/// True when an instance of `sub_cls` can be safely cast to `sup_cls`
/// (`IsAssignableFrom`). Returns `false` on host or null arguments.
pub fn is_assignable_from(sub_cls : JObject, sup_cls : JObject) -> Bool {
  if !is_android() {
    return false
  }
  defer keepalive(sub_cls)
  defer keepalive(sup_cls)
  jni_is_assignable_from(sub_cls, sup_cls) != 0
}

///|
/// True when `obj` is an instance of Java class `cls` (`IsInstanceOf`).
/// Returns `false` on host or null arguments.
pub fn is_instance_of_class(obj : JObject, cls : JObject) -> Bool {
  if !is_android() {
    return false
  }
  defer keepalive(obj)
  defer keepalive(cls)
  jni_is_instance_of_class(obj, cls) != 0
}

///|
/// Allocates an uninitialized Java object of class `cls` without invoking a
/// constructor (`AllocObject`).
/// Raises `JniError::unavailable()` on host, or `JniError::Exception` if Java
/// throws (for example `InstantiationException` on an interface or abstract class).
pub fn alloc_object(cls : JObject) -> JObject? raise JniError {
  if !is_android() {
    raise JniError::unavailable()
  }
  defer keepalive(cls)
  let raw = jni_alloc_object(cls)
  if jni_is_null(raw) != 0 {
    check_jni()
    return None
  }
  Some(jni_assume_object(raw))
}

///|
/// Converts a `java.lang.reflect.Method` or `Constructor` to a `JMethod`
/// (`FromReflectedMethod`). Returns a null `JMethod` on host or failure.
pub fn from_reflected_method(method_obj : JObject) -> JMethod {
  if !is_android() {
    return jni_null_method()
  }
  defer keepalive(method_obj)
  jni_from_reflected_method(method_obj)
}

///|
/// Converts a `JMethod` declared on `cls` to a `java.lang.reflect.Method` or
/// `Constructor` (`ToReflectedMethod`). Returns `None` on host or failure.
pub fn to_reflected_method(
  cls : JObject,
  mid : JMethod,
  is_static : Bool,
) -> JObject? {
  if !is_android() {
    return None
  }
  defer keepalive(cls)
  adopt_object(jni_to_reflected_method(cls, mid, if is_static { 1 } else { 0 }))
}

///|
/// Converts a `java.lang.reflect.Field` to a `JField` (`FromReflectedField`).
/// Returns a null `JField` on host or failure.
pub fn from_reflected_field(field_obj : JObject) -> JField {
  if !is_android() {
    return jni_null_field()
  }
  defer keepalive(field_obj)
  jni_from_reflected_field(field_obj)
}

///|
/// Converts a `JField` declared on `cls` to a `java.lang.reflect.Field`
/// (`ToReflectedField`). Returns `None` on host or failure.
pub fn to_reflected_field(
  cls : JObject,
  fid : JField,
  is_static : Bool,
) -> JObject? {
  if !is_android() {
    return None
  }
  defer keepalive(cls)
  adopt_object(jni_to_reflected_field(cls, fid, if is_static { 1 } else { 0 }))
}

///|
/// Instantiates the Java `Throwable` subclass `class_slash` (slash-separated
/// internal name, e.g. `b"java/lang/IllegalArgumentException"`) with UTF-16
/// `message` and stashes it into the thread's pending JNI exception slot so
/// `check_jni()` raises `JniError::Exception` or the enclosing JNI entry throws
/// it into Java. No-op on non-Android hosts.
pub fn throw_new(class_slash : Bytes, message : String) -> Unit {
  if !is_android() {
    return
  }
  jni_throw_new(class_slash, message)
}

///|
/// Stashes an existing Java `Throwable` into the thread's pending JNI exception
/// slot so `check_jni()` raises `JniError::Exception` or the enclosing JNI entry
/// throws it back into Java. No-op on non-Android hosts.
pub fn rethrow(throwable : JObject) -> Unit {
  if !is_android() {
    return
  }
  defer keepalive(throwable)
  jni_rethrow(throwable)
}

// --- 4. Runtime In-Memory DEX Loader (API 26+) ---

///|
let m_dex_thread_current : MemberCell = MemberCell::make(
  b"java/lang/Thread", b"currentThread", b"()Ljava/lang/Thread;", true,
)

///|
let m_dex_thread_get_ccl : MemberCell = MemberCell::make(
  b"java/lang/Thread", b"getContextClassLoader", b"()Ljava/lang/ClassLoader;", false,
)

///|
let m_dex_alloc_direct : MemberCell = MemberCell::make(
  b"java/nio/ByteBuffer", b"allocateDirect", b"(I)Ljava/nio/ByteBuffer;", true,
)

///|
let m_dex_in_memory_init : MemberCell = MemberCell::make(
  b"dalvik/system/InMemoryDexClassLoader", b"<init>", b"(Ljava/nio/ByteBuffer;Ljava/lang/ClassLoader;)V",
  false,
)

///|
let m_dex_load_class : MemberCell = MemberCell::make(
  b"java/lang/ClassLoader", b"loadClass", b"(Ljava/lang/String;)Ljava/lang/Class;",
  false,
)

///|
fn default_dex_parent_loader() -> JObject {
  match m_dex_thread_current.invoke_static_obj(Args::make(0)) {
    Some(thread) =>
      match m_dex_thread_get_ccl.invoke_obj(thread, Args::make(0)) {
        Some(ccl) => return ccl
        None => ()
      }
    None => ()
  }
  match adopt_object(jni_prim_app_loader()) {
    Some(loader) => loader
    None => null_object()
  }
}

///|
/// Loads a DEX payload in memory via `dalvik.system.InMemoryDexClassLoader`
/// (API 26+), returning the created `ClassLoader` `JObject`.
/// Copies `dex` into a Java-owned `ByteBuffer.allocateDirect` (so ART keeps the
/// backing memory alive for the loader's lifetime) and defaults `parent_loader`
/// to `Thread.currentThread().getContextClassLoader()` or the cached app loader.
/// Raises `JniError::unavailable()` on non-Android hosts, or `JniError` if the
/// DEX header is invalid or rejected by ART.
pub fn load_dex_bytes(
  dex : BytesView,
  parent_loader? : JObject,
) -> JObject raise JniError {
  if !is_android() {
    raise JniError::unavailable()
  }
  require_api(26)
  // Standard DEX header is 112 bytes starting with "dex\n". ART's
  // InMemoryDexClassLoader logs and swallows malformed-DEX IOExceptions instead
  // of throwing, so validate the header up front.
  if dex.length() < 112 ||
    dex[0] != b'd' ||
    dex[1] != b'e' ||
    dex[2] != b'x' ||
    dex[3] != b'\n' {
    throw_new(b"java/lang/IllegalArgumentException", "invalid DEX header")
    check_jni()
    raise Missing
  }
  let alloc_args = m_dex_alloc_direct.borrow_args(1)
  alloc_args.set_i32(0, dex.length())
  let jbuf_opt = m_dex_alloc_direct.invoke_static_obj(alloc_args)
  m_dex_alloc_direct.release_args()
  check_jni()
  let buf_obj = match jbuf_opt {
    Some(o) => o
    None => raise Missing
  }
  match DirectBuffer::wrap(buf_obj) {
    Some(wrapped) => if !wrapped.write_bytes_view(0, dex) { raise Missing }
    None => raise Missing
  }
  let parent = match parent_loader {
    Some(p) => p
    None => default_dex_parent_loader()
  }
  let args = m_dex_in_memory_init.borrow_args(2)
  defer m_dex_in_memory_init.release_args()
  defer keepalive(buf_obj)
  defer keepalive(parent)
  args.set_obj(0, buf_obj)
  args.set_obj(1, parent)
  let made = m_dex_in_memory_init.invoke_new(args)
  check_jni()
  match made {
    Some(loader) => loader
    None => raise Missing
  }
}

///|
/// Loads a class by binary dotted name (for example `"com.example.Plugin"`)
/// from `loader` via `ClassLoader.loadClass(String)`.
/// Raises `JniError::unavailable()` on non-Android hosts, or
/// `JniError::Exception` (such as `ClassNotFoundException`) on failure.
pub fn load_dex_class(
  loader : JObject,
  dotted_name : String,
) -> JObject raise JniError {
  if !is_android() {
    raise JniError::unavailable()
  }
  let args = m_dex_load_class.borrow_args(1)
  defer {
    args.drop_locals()
    m_dex_load_class.release_args()
  }
  defer keepalive(loader)
  args.set_string(0, dotted_name)
  let made = m_dex_load_class.invoke_obj(loader, args)
  check_jni()
  match made {
    Some(cls) => cls
    None => raise Missing
  }
}
