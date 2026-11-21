# jni

MoonBit bindings to JNI. UI and logic stay in MoonBit. The Activity class is generated at pack time. There is no Kotlin source in the app.

## Layout

| Path | Role |
| --- | --- |
| `JniRuntime/` | C trampolines over `JNIEnv`. Global-ref `JObject`. |
| `JniEncode/` | JVM descriptor parser. |
| `JniTools/` | Class IR → `.generated.mbt`. Also writes each SDK package's `README.md`. |
| `JniUi/` | Tree of widgets, diffed onto the generated view classes. |
| `JavaLang/` `AndroidWidget/` … | One package per Java package. |
| `examples/hello/` `examples/counter/` `examples/notes/` | Emulator apps. |

MoonBit never calls through the `JNIEnv` function table. A checked Java exception is `raise JniError`.

## Build

```bash
source scripts/env.sh
./scripts/new-app.sh counter
./scripts/android-apk.sh counter
moon test --target native -p jni/JniEncode -p jni/JniTools -p jni/JniRuntime
./scripts/android-test.sh
moon run JniGen --target native -- --readmes
```

Set `JNI_ANDROID_ENV` to the script that exports the Android SDK, NDK, and JDK, then `source scripts/env.sh`. That puts `adb` on `PATH`. Android compiles use `MOON_CC=scripts/android-cc/cc` and `_build/android-arm64`. `android-test.sh` runs `*_device_test.mbt` on `ANDROID_SERIAL` (the first emulator when unset). The test APK is debuggable, so CheckJNI is on, and the build is `--release`, same as `android-apk.sh`.

The Activity entry returns the UI thread. Blocking platform calls suspend on `CallBox` inside `@async`.

## Package READMEs

`JniTools` writes `<Pkg>/README.md` for every directory that contains a `*.generated.mbt` (`--readmes`, and again whenever that package is generated). Do not hand-edit those files.

## Do not

- Call `JNIEnv` function pointers from `.mbt`.
- Hand-edit `generated/` or a package `README.md`.
- Treat a host-only debug test as acceptance. Device tests run under CheckJNI in release.
