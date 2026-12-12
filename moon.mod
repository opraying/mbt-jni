// JNI runtime for MoonBit. C talks to JNIEnv; generated Android facades
// come from JniTools. No Rust dependency.
//
// Kotlin/Java stays a process shell (Activity entry). Widget trees and
// business logic are MoonBit.

name = "opraying/jni"

version = "0.1.14"

readme = "README.md"

repository = "https://github.com/opraying/mbt-jni"

license = "Apache-2.0"

keywords = [ "jni", "android", "moonbit" ]

preferred_target = "native"

supported_targets = "native"

description = "JNI runtime + JVM descriptors + binding emitter for MoonBit"

// -llog / -landroid for JNI_TARGET. See scripts/prebuild.mbtx (pure MoonBit,
// run by moon itself; no node). Not moon.pkg (F7).

options(
  "--moonbit-unstable-prebuild": "scripts/prebuild.mbtx",
)
