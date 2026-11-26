///|
test "primitives and object" {
  assert_true(JType::parse("I") == Ok(Int))
  assert_true(JType::parse("V") == Ok(Void))
  assert_true(
    JType::parse("Ljava/lang/String;") == Ok(Object("java/lang/String")),
  )
  assert_true(JType::parse("[I") == Ok(Array(Int)))
  assert_true(
    JType::parse("[[Ljava/lang/Object;") ==
    Ok(Array(Array(Object("java/lang/Object")))),
  )
}

///|
test "method descriptor" {
  let desc = MethodDesc::parse("(Landroid/content/Context;)V").unwrap()
  assert_true(desc.ret == Void)
  assert_true(desc.args.length() == 1)
  assert_true(desc.args[0] == Object("android/content/Context"))
}

///|
test "reject junk" {
  assert_true(MethodDesc::parse("V") is Err(_))
  assert_true(JType::parse("Ljava/lang/String") is Err(_))
  assert_true(MethodDesc::parse("(I)Vjunk") is Err(_))
}
