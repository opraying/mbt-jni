///|
/// One Java method the emitter knows about. Hand-built for now;
/// a later jar reader fills the same struct (Objc2Tools HeaderIr analogue).

///|
/// One Java method. `checked_throws` is only exceptions the caller must
/// handle: subclasses of `Exception` that are not `RuntimeException` or
/// `Error`. Empty means the MoonBit signature does not `raise`.
pub struct MethodIr {
  owner : String
  name : String
  descriptor : String
  is_ctor : Bool
  is_static : Bool
  checked_throws : Array[String]
}

///|
/// `Unknown` is what the class file did not say. `Nullable` wins over `NonNull`.
pub enum NullKind {
  Unknown
  NonNull
  Nullable
}
