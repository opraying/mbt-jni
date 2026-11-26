///|
test "package readme links to the Android reference when the page exists" {
  assert_eq(
    java_package_of("/// java: android.widget.TextView\n"),
    "android.widget",
  )
  assert_eq(
    package_readme("AndroidWidget", "android.widget"),
    "# AndroidWidget\n\nMoonBit bindings to [android.widget](https://developer.android.com/reference/android/widget/package-summary).\n\nPart of [jni](../README.md).\n",
  )
  assert_eq(
    package_readme(
      "BillingInternal", "com.google.android.gms.internal.play_billing",
    ),
    "# BillingInternal\n\nMoonBit bindings to `com.google.android.gms.internal.play_billing`.\n\nPart of [jni](../README.md).\n",
  )
}
