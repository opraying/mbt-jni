///|
test "OrgJson JsonView and JsonInput constructors" {
  let a = @OrgJson.JsonView::Int(42L)
  let b = @OrgJson.JsonView::Int(42L)
  assert_eq(a, b)
  assert_eq(a.to_string(), "Int(42)")
  assert_eq(@OrgJson.JsonView::Null.to_string(), "Null")
  assert_eq(@OrgJson.JsonView::Bool(true).to_string(), "Bool(true)")
  assert_eq(@OrgJson.JsonView::Number(1.5).to_string(), "Number(1.5)")
  assert_eq(@OrgJson.JsonView::String("hi").to_string(), "String(hi)")

  let inp : @OrgJson.JsonInput = @OrgJson.ToJsonValue::to_json_value(7)
  assert_eq(inp, @OrgJson.JsonInput::Int(7L))
  assert_eq(
    @OrgJson.ToJsonValue::to_json_value("k"),
    @OrgJson.JsonInput::Str("k"),
  )
  assert_eq(
    @OrgJson.ToJsonValue::to_json_value(true),
    @OrgJson.JsonInput::Bool(true),
  )
  assert_eq(
    @OrgJson.ToJsonValue::to_json_value(2.5),
    @OrgJson.JsonInput::Float(2.5),
  )
}
