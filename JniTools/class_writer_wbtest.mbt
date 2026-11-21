///|
test "writer roundtrip keeps the class shape" {
  let builder = ClassBuilder::new("demo/Child", "demo/Parent")
  builder.add_interface("java/lang/Runnable")
  builder.add_field(ACC_PUBLIC, "handle", "J")
  let super_init = builder.method_ref("demo/Parent", "<init>", "()V")
  let code = ClassBytes::new()
  code.op(0x2A)
  code.op(0xB7)
  code.u16(super_init)
  code.op(0xB1)
  builder.add_code(ACC_PUBLIC, "<init>", "()V", code, 1, 1)
  builder.add_native(ACC_PUBLIC | ACC_STATIC | ACC_NATIVE, "nRun", "()V", false)
  let bytes = builder.emit()
  assert_eq(bytes[6].to_int(), 0)
  assert_eq(bytes[7].to_int(), 49)
  match ClassFile::parse(bytes) {
    Err(err) => assert_eq(err, "")
    Ok(file) => {
      assert_eq(file.this_class, "demo/Child")
      assert_true(file.super_class == "demo/Parent")
      assert_true(file.interfaces.length() == 1)
      assert_true(file.interfaces[0] == "java/lang/Runnable")
      assert_true(file.fields.length() == 1)
      assert_true(file.fields[0].name == "handle")
      assert_true(file.fields[0].descriptor == "J")
      assert_true(file.methods.length() == 2)
    }
  }
}

///|
test "generated activity and adapter parse" {
  match ClassFile::parse(mbt_activity_class("mbt_hello")) {
    Err(_) => assert_true(false)
    Ok(file) => {
      assert_true(file.this_class == "mbt/runtime/MbtActivity")
      assert_true(file.super_class == "android/app/Activity")
      assert_true(cw_has(file, "onCreate"))
      assert_true(cw_has(file, "nCreate"))
      assert_true(cw_has(file, "<init>"))
      assert_true(cw_has(file, "dispatchonCreate"))
    }
  }
  match ClassFile::parse(mbt_adapter_class()) {
    Err(_) => assert_true(false)
    Ok(file) => {
      assert_true(file.super_class == "android/widget/BaseAdapter")
      assert_true(cw_has(file, "getView"))
      assert_true(cw_has(file, "getCount"))
      assert_true(cw_has(file, "nView"))
    }
  }
  match ClassFile::parse(mbt_bench_class()) {
    Err(err) => assert_eq(err, "")
    Ok(file) => {
      assert_true(cw_has(file, "plain"))
      assert_true(cw_has(file, "fast"))
      assert_true(cw_has(file, "bench"))
    }
  }
}

///|
fn cw_has(file : ClassFile, name : String) -> Bool {
  let mut i = 0
  while i < file.methods.length() {
    if file.methods[i].name == name {
      return true
    }
    i = i + 1
  }
  false
}
