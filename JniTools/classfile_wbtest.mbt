///|
/// `demo.Reader`, javac 17 (major 61). Bytes match `testdata/Reader.class`.
/// public Reader(); public void ping(); public int read() throws java.io.IOException;
/// public static int count().
test "parse demo.Reader methods" {
  match ClassFile::parse(cf_reader_bytes()) {
    Err(_) => assert_true(false)
    Ok(file) => {
      assert_true(file.this_class == "demo/Reader")
      assert_true(file.methods.length() == 4)
      match cf_find(file, "<init>") {
        None => assert_true(false)
        Some(m) => {
          assert_true(m.descriptor == "()V")
          assert_true(!m.is_static)
          assert_true(m.is_public)
          assert_true(m.throws.length() == 0)
          let ir = m.to_method_ir(file.this_class, [])
          assert_true(ir.owner == "demo/Reader")
          assert_true(ir.name == "<init>")
          assert_true(ir.is_ctor)
          assert_true(!ir.is_static)
          assert_true(ir.checked_throws.length() == 0)
        }
      }
      match cf_find(file, "ping") {
        None => assert_true(false)
        Some(m) => {
          assert_true(m.descriptor == "()V")
          assert_true(!m.is_static)
          assert_true(m.is_public)
          assert_true(m.throws.length() == 0)
        }
      }
      match cf_find(file, "read") {
        None => assert_true(false)
        Some(m) => {
          assert_true(m.descriptor == "()I")
          assert_true(!m.is_static)
          assert_true(m.is_public)
          assert_true(m.throws.length() == 1)
          assert_true(m.throws[0] == "java/io/IOException")
          let ir = m.to_method_ir(file.this_class, m.throws)
          assert_true(!ir.is_ctor)
          assert_true(ir.descriptor == "()I")
          assert_true(ir.checked_throws.length() == 1)
          assert_true(ir.checked_throws[0] == "java/io/IOException")
        }
      }
      match cf_find(file, "count") {
        None => assert_true(false)
        Some(m) => {
          assert_true(m.descriptor == "()I")
          assert_true(m.is_static)
          assert_true(m.is_public)
          assert_true(m.throws.length() == 0)
          let ir = m.to_method_ir(file.this_class, [])
          assert_true(ir.is_static)
          assert_true(!ir.is_ctor)
        }
      }
    }
  }
}

///|
test "truncated class file is an error" {
  match ClassFile::parse(Bytes::make(0, b'\x00')) {
    Err(_) => assert_true(true)
    Ok(_) => assert_true(false)
  }
  let full = cf_reader_bytes()
  match ClassFile::parse(cf_prefix(full, 8)) {
    Err(_) => assert_true(true)
    Ok(_) => assert_true(false)
  }
  match ClassFile::parse(cf_prefix(full, full.length() - 1)) {
    Err(_) => assert_true(true)
    Ok(_) => assert_true(false)
  }
}

///|
fn cf_find(file : ClassFile, name : String) -> ClassMethod? {
  let mut i = 0
  while i < file.methods.length() {
    if file.methods[i].name == name {
      return Some(file.methods[i])
    }
    i = i + 1
  }
  None
}

///|
fn cf_prefix(bytes : Bytes, n : Int32) -> Bytes {
  Bytes::makei(n, i => bytes[i])
}

///|
fn cf_reader_bytes() -> Bytes {
  b"\xca\xfe\xba\xbe\x00\x00\x00\x3d\x00\x14\x0a\x00\x02\x00\x03\x07\x00\x04\x0c\x00\x05\x00\x06\x01\x00\x10\x6a\x61\x76\x61\x2f\x6c\x61\x6e\x67\x2f\x4f\x62\x6a\x65\x63\x74\x01\x00\x06\x3c\x69\x6e\x69\x74\x3e\x01\x00\x03\x28\x29\x56\x07\x00\x08\x01\x00\x0b\x64\x65\x6d\x6f\x2f\x52\x65\x61\x64\x65\x72\x01\x00\x04\x43\x6f\x64\x65\x01\x00\x0f\x4c\x69\x6e\x65\x4e\x75\x6d\x62\x65\x72\x54\x61\x62\x6c\x65\x01\x00\x04\x70\x69\x6e\x67\x01\x00\x04\x72\x65\x61\x64\x01\x00\x03\x28\x29\x49\x01\x00\x0a\x45\x78\x63\x65\x70\x74\x69\x6f\x6e\x73\x07\x00\x10\x01\x00\x13\x6a\x61\x76\x61\x2f\x69\x6f\x2f\x49\x4f\x45\x78\x63\x65\x70\x74\x69\x6f\x6e\x01\x00\x05\x63\x6f\x75\x6e\x74\x01\x00\x0a\x53\x6f\x75\x72\x63\x65\x46\x69\x6c\x65\x01\x00\x0b\x52\x65\x61\x64\x65\x72\x2e\x6a\x61\x76\x61\x00\x21\x00\x07\x00\x02\x00\x00\x00\x00\x00\x04\x00\x01\x00\x05\x00\x06\x00\x01\x00\x09\x00\x00\x00\x1d\x00\x01\x00\x01\x00\x00\x00\x05\x2a\xb7\x00\x01\xb1\x00\x00\x00\x01\x00\x0a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x06\x00\x01\x00\x0b\x00\x06\x00\x01\x00\x09\x00\x00\x00\x19\x00\x00\x00\x01\x00\x00\x00\x01\xb1\x00\x00\x00\x01\x00\x0a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x08\x00\x01\x00\x0c\x00\x0d\x00\x02\x00\x09\x00\x00\x00\x1a\x00\x01\x00\x01\x00\x00\x00\x02\x03\xac\x00\x00\x00\x01\x00\x0a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x0b\x00\x0e\x00\x00\x00\x04\x00\x01\x00\x0f\x00\x09\x00\x11\x00\x0d\x00\x01\x00\x09\x00\x00\x00\x1a\x00\x01\x00\x00\x00\x00\x00\x02\x04\xac\x00\x00\x00\x01\x00\x0a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x0f\x00\x01\x00\x12\x00\x00\x00\x02\x00\x13"
}

///|
/// `demo.Consts`, javac 17. Bytes match `testdata/Consts.class`.
/// Rebuild: javac --release 17 JniTools/testdata/Consts.java
test "parse demo.Consts fields and constants" {
  match ClassFile::parse(cf_consts_bytes()) {
    Err(_) => assert_true(false)
    Ok(file) => {
      assert_true(file.this_class == "demo/Consts")
      assert_true(file.super_class == "java/lang/Object")
      assert_true(file.interfaces.length() == 1)
      assert_true(file.interfaces[0] == "java/lang/Runnable")
      assert_true(file.fields.length() == 5)
      match cf_field(file, "VISIBLE") {
        None => assert_true(false)
        Some(field) => {
          assert_true(field.is_static && field.is_final)
          match field.constant {
            Some(Int(0)) => assert_true(true)
            _ => assert_true(false)
          }
        }
      }
      match cf_field(file, "slot") {
        None => assert_true(false)
        Some(field) => {
          assert_true(!field.is_static)
          assert_true(field.constant is None)
        }
      }
      let src = emit_wrapper(
        file.this_class,
        file.super_class,
        file.interfaces,
        [],
        file.fields,
      )
      assert_true(src.contains("pub const VISIBLE : Int = 0"))
      assert_true(src.contains("pub const BIG : Int64 = 3L"))
      assert_true(src.contains("pub const LABEL : String = \"ok\""))
      assert_true(src.contains("FieldCell::make"))
      assert_true(src.contains("Consts::get_slot(self : Consts) -> Int"))
      assert_true(src.contains("Consts::get_shared() -> Int"))
      assert_true(src.contains("Consts::as_object(self : Consts) -> Object"))
      assert_true(
        src.contains("Consts::as_runnable(self : Consts) -> Runnable"),
      )
      assert_true(src.contains("from_jobject(self.0)"))
      assert_true(!src.contains("as_object(self : Consts) -> Object {\n  jni"))
    }
  }
}

///|
fn cf_field(file : ClassFile, name : String) -> ClassField? {
  let mut i = 0
  while i < file.fields.length() {
    if file.fields[i].name == name {
      return Some(file.fields[i])
    }
    i = i + 1
  }
  None
}

///|
fn cf_consts_bytes() -> Bytes {
  b"\xca\xfe\xba\xbe\x00\x00\x00\x3d\x00\x1e\x0a\x00\x02\x00\x03\x07\x00\x04\x0c\x00\x05\x00\x06\x01\x00\x10\x6a\x61\x76\x61\x2f\x6c\x61\x6e\x67\x2f\x4f\x62\x6a\x65\x63\x74\x01\x00\x06\x3c\x69\x6e\x69\x74\x3e\x01\x00\x03\x28\x29\x56\x07\x00\x08\x01\x00\x0b\x64\x65\x6d\x6f\x2f\x43\x6f\x6e\x73\x74\x73\x07\x00\x0a\x01\x00\x12\x6a\x61\x76\x61\x2f\x6c\x61\x6e\x67\x2f\x52\x75\x6e\x6e\x61\x62\x6c\x65\x01\x00\x07\x56\x49\x53\x49\x42\x4c\x45\x01\x00\x01\x49\x01\x00\x0d\x43\x6f\x6e\x73\x74\x61\x6e\x74\x56\x61\x6c\x75\x65\x03\x00\x00\x00\x00\x01\x00\x03\x42\x49\x47\x01\x00\x01\x4a\x05\x00\x00\x00\x00\x00\x00\x00\x03\x01\x00\x05\x4c\x41\x42\x45\x4c\x01\x00\x12\x4c\x6a\x61\x76\x61\x2f\x6c\x61\x6e\x67\x2f\x53\x74\x72\x69\x6e\x67\x3b\x08\x00\x16\x01\x00\x02\x6f\x6b\x01\x00\x04\x73\x6c\x6f\x74\x01\x00\x06\x73\x68\x61\x72\x65\x64\x01\x00\x04\x43\x6f\x64\x65\x01\x00\x0f\x4c\x69\x6e\x65\x4e\x75\x6d\x62\x65\x72\x54\x61\x62\x6c\x65\x01\x00\x03\x72\x75\x6e\x01\x00\x0a\x53\x6f\x75\x72\x63\x65\x46\x69\x6c\x65\x01\x00\x0b\x43\x6f\x6e\x73\x74\x73\x2e\x6a\x61\x76\x61\x00\x21\x00\x07\x00\x02\x00\x01\x00\x09\x00\x05\x00\x19\x00\x0b\x00\x0c\x00\x01\x00\x0d\x00\x00\x00\x02\x00\x0e\x00\x19\x00\x0f\x00\x10\x00\x01\x00\x0d\x00\x00\x00\x02\x00\x11\x00\x19\x00\x13\x00\x14\x00\x01\x00\x0d\x00\x00\x00\x02\x00\x15\x00\x01\x00\x17\x00\x0c\x00\x00\x00\x09\x00\x18\x00\x0c\x00\x00\x00\x02\x00\x01\x00\x05\x00\x06\x00\x01\x00\x19\x00\x00\x00\x1d\x00\x01\x00\x01\x00\x00\x00\x05\x2a\xb7\x00\x01\xb1\x00\x00\x00\x01\x00\x1a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x03\x00\x01\x00\x1b\x00\x06\x00\x01\x00\x19\x00\x00\x00\x19\x00\x00\x00\x01\x00\x00\x00\x01\xb1\x00\x00\x00\x01\x00\x1a\x00\x00\x00\x06\x00\x01\x00\x00\x00\x0a\x00\x01\x00\x1c\x00\x00\x00\x02\x00\x1d"
}
