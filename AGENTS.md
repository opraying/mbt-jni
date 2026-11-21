# opraying/jni

MoonBit bindings to JNI and the Android SDK. UI and logic stay in MoonBit. The Activity class (`mbt.runtime.MbtActivity`) is generated as JVM bytecode at pack time; apps contain no Kotlin or Java source.

See [BUILD.md](BUILD.md) for build/generate/packaging workflows and [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md) for the translator contract.

## Layout

| Path | Role |
| --- | --- |
| `JniRuntime/` | Hand-written C trampolines over `JNIEnv`, global-ref `JObject`, GIL, `JLocal`, `JWeak`, `CallBox`. |
| `JniEncode/` | Pure MoonBit JVM descriptor parser. |
| `JniTools/` | Classfile reader/writer + IR → `*.generated.mbt`. Also writes each SDK package's `README.md`. |
| `JniGen/` | CLI entry point for `JniTools.run_generate`. |
| `JniHostGen/` | Pack-time emitter for `MbtActivity.class`, `MbtAdapter.class`, `MbtBench.class`. |
| `JniUi/` | Declarative widget tree diffed onto generated Android view classes. |
| `JavaLang/` `AndroidApp/` `AndroidWidget/` … | One MoonBit package per Java package (generated stubs symlinked from `generated/<Pkg>/`). |
| `examples/` | Emulator apps (`counter`, `hello`, `notes`, `bench`, `abort`, `device-test`). |

MoonBit never calls through the `JNIEnv` function table. A checked Java exception raises `JniError`.

## Build & quality gates

```bash
# Unified front end
./scripts/jni-build.sh generate JavaLang AndroidOs AndroidContent AndroidView AndroidWidget AndroidApp --with-deps -j 8
./scripts/jni-build.sh test              # host unit tests (JniEncode, JniTools, JniRuntime)
./scripts/jni-build.sh check             # 0-warning moon check
./scripts/jni-build.sh apk notes         # multi-ABI APK (requires env.sh)
./scripts/jni-build.sh device-test       # emulator CheckJNI tests (requires env.sh)
./scripts/jni-build.sh bench             # release JNI microbenchmark
./scripts/jni-build.sh pack              # consumer SDK tarball (_release/jni-<ver>.tar.gz)

# Quality gates
./scripts/ci.sh                          # host unit tests + check-tree.sh + 0-warning check
./scripts/ci.sh --device                 # also run ./scripts/android-test.sh
./scripts/check-tree.sh                  # verify generated symlinks and hand-written moon.pkg imports
./scripts/api-snapshot.sh save           # snapshot */pkg.generated.mbti
./scripts/api-snapshot.sh diff           # detect breaking public API changes
./scripts/test-sdk-consumer.sh           # verify packed SDK in an isolated external consumer
```

For Android builds and device tests, set `JNI_ANDROID_ENV` to the script that exports the Android SDK, NDK, and JDK 17, then `source scripts/env.sh`. Android compiles use `MOON_CC=scripts/android-cc/cc` with per-ABI `--target-dir` directories (`_build/android-arm64`, `_build/android-x86_64`, `_build/android-armv7`). `scripts/android-test.sh` runs `*_device_test.mbt` on `ANDROID_SERIAL` (default `emulator-5554`) in `--release` with CheckJNI enabled.

The Activity entry returns the UI thread. Blocking platform calls suspend on `CallBox` inside `@async` on a dedicated async thread (`start_async`), while UI mutations marshal back via `run_on_main`.

## Package READMEs

`JniTools` writes `<Pkg>/README.md` for every directory that contains a `*.generated.mbt` (`moon run JniGen --target native -- --readmes`, and again whenever that package is generated). Do not hand-edit those files.

## Do not

- Call `JNIEnv` function pointers from `.mbt`.
- Hand-edit `generated/` or a package `README.md`.
- Put `-llog` / `-landroid` link flags in `moon.pkg` (they belong in `scripts/prebuild.py`).
- Treat a host-only debug test as acceptance for runtime changes. Device tests run under CheckJNI in `--release`.
