///|
test "runtime exceptions are not part of the signature" {
  let parents = [
    "java/lang/NumberFormatException", "java/lang/IllegalArgumentException", "java/lang/RuntimeException",
    "java/lang/Exception", "java/lang/Throwable",
  ]
  assert_true(!is_checked_exception(parents))
}

///|
test "IOException is checked" {
  let parents = [
    "java/io/IOException", "java/lang/Exception", "java/lang/Throwable",
  ]
  assert_true(is_checked_exception(parents))
  let kept = checked_throws([
    (
      "java/lang/NumberFormatException",
      [
        "java/lang/NumberFormatException", "java/lang/RuntimeException", "java/lang/Exception",
        "java/lang/Throwable",
      ],
    ),
    (
      "java/io/IOException",
      ["java/io/IOException", "java/lang/Exception", "java/lang/Throwable"],
    ),
  ])
  assert_true(kept.length() == 1)
  assert_true(kept[0] == "java/io/IOException")
}
