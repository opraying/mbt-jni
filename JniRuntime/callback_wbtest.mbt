///|
#borrow(objs, first, second)
extern "C" fn jni_wb_fixed_obj_matches(
  objs : FixedArray[JObject],
  n : Int32,
  first : JObject,
  second : JObject,
) -> Int32 = "jni_wb_fixed_obj_matches"

///|
test "FixedArray[JObject] passes direct element pointers matching void **classes in C" {
  let first = jni_marker_object()
  let second = jni_marker_object()
  let objs = FixedArray::from_array([first, second][:])
  assert_eq(jni_wb_fixed_obj_matches(objs, objs.length(), first, second), 1)
}
