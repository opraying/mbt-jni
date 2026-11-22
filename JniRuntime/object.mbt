///|
/// JNIEnv*. Valid only on the thread that received it, for that native call.
#external
pub type JniEnv

///|
/// Java object MoonBit owns. Payload is a JNI global ref.
/// Finalizer calls DeleteGlobalRef (attaching the VM if it has to).
pub type JObject

///|
/// C stand-in for `JObject?`. Option of a GC type has no C ABI.
#external
pub type NullableObject

///|
/// jmethodID. Immortal for a loaded framework class. Not a Java object.
#external
pub type JMethod

///|
/// jfieldID. Immortal for a loaded framework class. Not a Java object.
#external
pub type JField

///|
/// A JNI local ref. Valid only inside the `with_local_frame` that produced it,
/// unless `promote` consumes it and returns a `JObject`. Not a global ref.
#external
pub type JLocal

///|
/// Same bits as a `JObject`, without reference counting.
/// Only the resident class cache uses this, so a hot call does not incref
/// the class. Not for ordinary objects: those stay `JObject` and keep
/// their global ref alive through the MoonBit value.
#external
type JHandle

///|
/// JNI failure, raised like `CocoaError`. `Exception` is a global-ref
/// throwable. `Missing` is a null result with no pending exception.
pub(all) suberror JniError {
  Exception(JObject)
  Missing
}

///|
/// `Exception` prints the throwable's `Throwable.toString()`, for example
/// `java.io.IOException: disk full`. `Missing` prints `JniError.Missing`.
/// Printing calls into the JVM, so it needs a JNI-attached thread; when
/// `toString()` is unavailable it falls back to `JniError.Exception`.
pub impl Show for JniError with output(self, logger) {
  match self {
    Exception(ex) => {
      let msg = ex.to_string()
      logger.write_string(if msg == "" { "JniError.Exception" } else { msg })
    }
    Missing => logger.write_string("JniError.Missing")
  }
}

///|
pub extend JniError with Show::{output, to_string}

///|
/// `Exception`s are equal when they hold the same Java throwable
/// (`IsSameObject`); `Missing` equals `Missing`.
pub impl Eq for JniError with equal(self, other) {
  match (self, other) {
    (Exception(a), Exception(b)) => a == b
    (Missing, Missing) => true
    _ => false
  }
}

///|
pub extend JniError with Eq::{equal, not_equal}

///|
pub impl Debug for JniError with to_repr(self) {
  match self {
    Exception(ex) => Repr::opaque_("JniError.Exception", Repr::literal(ex.to_string()))
    Missing => Repr::literal("JniError.Missing")
  }
}

///|
pub extend JniError with Debug::{to_repr}

///|
let err_get_message_cell : MemberCell = MemberCell::make(
  b"java/lang/Throwable",
  b"getMessage",
  b"()Ljava/lang/String;",
  false,
)

///|
let err_object_get_class_cell : MemberCell = MemberCell::make(
  b"java/lang/Object",
  b"getClass",
  b"()Ljava/lang/Class;",
  false,
)

///|
let err_class_get_name_cell : MemberCell = MemberCell::make(
  b"java/lang/Class",
  b"getName",
  b"()Ljava/lang/String;",
  false,
)

///|
let err_print_stack_trace_cell : MemberCell = MemberCell::make(
  b"java/lang/Throwable",
  b"printStackTrace",
  b"(Ljava/io/PrintWriter;)V",
  false,
)

///|
let err_string_writer_init_cell : MemberCell = MemberCell::make(
  b"java/io/StringWriter",
  b"<init>",
  b"()V",
  false,
)

///|
let err_string_writer_to_string_cell : MemberCell = MemberCell::make(
  b"java/io/StringWriter",
  b"toString",
  b"()Ljava/lang/String;",
  false,
)

///|
let err_print_writer_init_cell : MemberCell = MemberCell::make(
  b"java/io/PrintWriter",
  b"<init>",
  b"(Ljava/io/Writer;)V",
  false,
)

///|
let err_print_writer_flush_cell : MemberCell = MemberCell::make(
  b"java/io/PrintWriter",
  b"flush",
  b"()V",
  false,
)

///|
/// The underlying Java `Throwable`, or `None` for `Missing`.
pub fn JniError::throwable(self : JniError) -> JObject? {
  match self {
    Exception(ex) => Some(ex)
    Missing => None
  }
}

///|
/// `Throwable.getMessage()`, or `""` for `Missing` / `null`.
pub fn JniError::message(self : JniError) -> String {
  match self {
    Exception(ex) =>
      match err_get_message_cell.invoke_string(ex, Args::make(0)) {
        Some(s) => s
        None => ""
      }
    Missing => ""
  }
}

///|
/// `Throwable.getClass().getName()`, or `""` for `Missing`.
pub fn JniError::class_name(self : JniError) -> String {
  match self {
    Exception(ex) =>
      match err_object_get_class_cell.invoke_obj(ex, Args::make(0)) {
        Some(cls) =>
          match err_class_get_name_cell.invoke_string(cls, Args::make(0)) {
            Some(name) => name
            None => ""
          }
        None => ""
      }
    Missing => ""
  }
}

///|
/// Full Java stack trace via `StringWriter` + `PrintWriter`, or `""` for `Missing`.
pub fn JniError::stack_trace(self : JniError) -> String {
  match self {
    Exception(ex) =>
      match err_string_writer_init_cell.invoke_new(Args::make(0)) {
        None => ""
        Some(sw) => {
          let pw_args = err_print_writer_init_cell.borrow_args(1)
          pw_args.set_obj(0, sw)
          let pw = err_print_writer_init_cell.invoke_new(pw_args)
          keepalive(sw)
          err_print_writer_init_cell.release_args()
          match pw {
            None => ""
            Some(writer) => {
              let st_args = err_print_stack_trace_cell.borrow_args(1)
              st_args.set_obj(0, writer)
              err_print_stack_trace_cell.invoke_void(ex, st_args)
              keepalive(writer)
              err_print_stack_trace_cell.release_args()
              err_print_writer_flush_cell.invoke_void(writer, Args::make(0))
              match
                err_string_writer_to_string_cell.invoke_string(
                  sw,
                  Args::make(0),
                ) {
                Some(s) => s
                None => ""
              }
            }
          }
        }
      }
    Missing => ""
  }
}

///|
/// True when `self` is `Exception(ex)` and `ex` is an instance of `class_name`
/// (JNI internal name such as `b"java/lang/IllegalArgumentException"`).
pub fn JniError::is_instance(self : JniError, class_name : Bytes) -> Bool {
  match self {
    Exception(ex) => jni_is_instance(ex, class_name) != 0
    Missing => false
  }
}

///|
#borrow(p)
extern "C" fn jni_is_null(p : NullableObject) -> Int32 = "jni_is_null"

///|
#borrow(p)
extern "C" fn jni_assume_object(p : NullableObject) -> JObject = "jni_assume_object"

///|
/// Open trait for `JObject` and every generated Java class wrapper.
pub(open) trait JavaObject {
  as_jobject(Self) -> JObject
  from_jobject(JObject) -> Self
  static_class_name() -> Bytes?
}

///|
pub impl JavaObject for JObject with as_jobject(self) {
  self
}

///|
pub impl JavaObject for JObject with from_jobject(obj) {
  obj
}

///|
pub impl JavaObject for JObject with static_class_name() {
  None
}

///|
pub extend JObject with JavaObject::{as_jobject, from_jobject, static_class_name}

///|
/// `IsInstanceOf` against `T::static_class_name()`. `None` when the class
/// name is unknown or the object is not an instance of it.
pub fn[T : JavaObject] cast(obj : JObject) -> T? {
  match T::static_class_name() {
    None => None
    Some(name) =>
      if jni_is_instance(obj, name) != 0 {
        Some(T::from_jobject(obj))
      } else {
        None
      }
  }
}

///|
#borrow(obj, name)
extern "C" fn jni_is_instance(obj : JObject, name : Bytes) -> Int = "jni_is_instance"

///|
#borrow(a, b)
extern "C" fn jni_same_object(a : JObject, b : JObject) -> Int = "jni_same_object"

///|
#borrow(obj)
extern "C" fn jni_identity_hash(obj : JObject) -> Int = "jni_identity_hash"

///|
pub impl Eq for JObject with equal(self, other) {
  jni_same_object(self, other) != 0
}

///|
pub extend JObject with Eq::{equal, not_equal}

///|
pub impl Hash for JObject with hash_combine(self, hasher) {
  hasher.combine_int(jni_identity_hash(self))
}

///|
pub extend JObject with Hash::{hash_combine, hash}

///|
#borrow(obj)
extern "C" fn jni_object_to_string(obj : JObject) -> NullableObject = "jni_object_to_string"

///|
pub impl Show for JObject with output(self, logger) {
  match adopt_object(jni_object_to_string(self)) {
    Some(value) => logger.write_string(value.as_string())
    None => logger.write_string("")
  }
}

///|
pub extend JObject with Show::{output, to_string}

///|
/// `<JObject: toString()>`, so `assert_eq` and `debug_inspect` work on handles.
pub impl Debug for JObject with to_repr(self) {
  Repr::opaque_("JObject", Repr::literal(self.to_string()))
}

///|
pub extend JObject with Debug::{to_repr}

///|
extern "C" fn jni_push_local_frame(capacity : Int) -> Int = "jni_push_local_frame"

///|
extern "C" fn jni_pop_local_frame() -> Unit = "jni_pop_local_frame"

///|
extern "C" fn jni_promote_local(made : JLocal) -> NullableObject = "jni_promote_local"

///|
/// `PushLocalFrame` / `PopLocalFrame` around `body`. Locals created inside
/// die when this returns. `promote` is the way to keep one.
pub fn[T] with_local_frame(
  capacity : Int,
  body : () -> T raise?,
) -> T raise {
  if jni_push_local_frame(capacity) == 0 {
    raise Missing
  }
  defer jni_pop_local_frame()
  body()
}

///|
/// Consumes the local ref and returns a global `JObject`.
pub fn JLocal::promote(self : JLocal) -> JObject? {
  adopt_object(jni_promote_local(self))
}

///|
/// The null `jobject`, for passing `null` to C. Never call a method on it.
pub fn null_object() -> JObject {
  jni_null_object()
}

///|
/// `None` for a null pointer, else the object.
pub fn adopt_object(p : NullableObject) -> JObject? {
  if jni_is_null(p) != 0 {
    None
  } else {
    Some(jni_assume_object(p))
  }
}

///|
extern "C" fn jni_failed() -> Int32 = "jni_failed"

///|
extern "C" fn jni_take_exception() -> NullableObject = "jni_take_exception"

///|
/// `NewObject` or a non-null return was null. Does not return.
pub fn abort_null() -> Unit {
  jni_abort_null()
}

///|
extern "C" fn jni_abort_null() -> Unit = "jni_abort_null"

///|
/// Raise if the last trampoline left a pending exception or failed.
pub fn check_jni() -> Unit raise JniError {
  if jni_failed() == 0 {
    return
  }
  match adopt_object(jni_take_exception()) {
    Some(ex) => raise Exception(ex)
    None => raise Missing
  }
}
