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

## Forced recipes (pick the closest row; do not invent moon loops)

| # | Situation | Command (run from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Inner loop: one package after a translator / `translation-config.toml` edit | `./scripts/jni-build.sh generate <Pkg> --with-deps` then `./scripts/jni-build.sh check` | `for p in …; generate $p`; `ci.sh` |
| R2 | Emitter schema bump or regenerate default Android platform set | `./scripts/jni-build.sh generate -j 8` then `./scripts/jni-build.sh check` | per-package generate; deleting `generated/.param-cache` unnecessarily |
| R3 | “Did I break types?” after a small MoonBit edit, no generate | `./scripts/jni-build.sh check` | per-package `moon check` loop; whole `ci.sh` |
| R4 | Host unit tests (`JniEncode`, `JniTools`, `JniRuntime`) | `./scripts/jni-build.sh test` | — |
| R5 | Tree / symlink / import invariants | `./scripts/check-tree.sh` | — |
| R6 | PR / release gate (**once**, at the end) | `./scripts/ci.sh` (add `--device` for emulator CheckJNI) | `ci.sh` after every file save |
| R7 | Consumer SDK tarball | `./scripts/jni-build.sh pack --check` | packing without `--check` when preparing a release |
| R8 | Android APK | `./scripts/jni-build.sh apk <example>` after `source scripts/env.sh` | generating androidx by crawling Maven |
| R9 | Android CheckJNI | `./scripts/jni-build.sh device-test` or `./scripts/ci.sh --device` | treating host `moon test JniRuntime` as device acceptance |
| R11 | After editing `JniRuntime/java`, `JniHostGen` or the stub emitter (`JniTools/subclass_stub.mbt`) | `./scripts/check-min-sdk.sh` | assuming `d8 --min-api` rejects newer APIs (it does not) |
| R10 | androidx bindings | `./scripts/gen-androidx.sh -j 8` with `JNI_ANDROIDX_DIRS` already populated | `curl` Google Maven / Aliyun POM-by-POM from REPL |
| R14 | Ignore generate stamp | `./scripts/jni-build.sh generate … --force` | deleting `generated/` as the first move |
| R15 | README-only refresh | `moon run JniGen --target native -- --readmes` | a full generate |
| R16 | Example apps end to end | `./scripts/jni-build.sh apk-smoke` (every online emulator; `ci.sh --smoke`) | hand-launching apps and eyeballing logcat |
| R17 | 32-bit / x86_64 ABI changes | `./scripts/jni-build.sh check-abi` (`ci.sh --abi`) | assuming an arm64 pass covers ILP32 |
| R18 | Whole device suite | `./scripts/jni-build.sh device-test --all` | `for p in …; android-test.sh -p $p` |

Platform extras: `./scripts/jni-build.sh bench`, `./scripts/api-snapshot.sh save|diff`, `./scripts/test-sdk-consumer.sh`.

For Android builds and device tests, set `JNI_ANDROID_ENV` to the script that exports the Android SDK, NDK, and JDK 17, then `source scripts/env.sh`. minSdk is 33: `ANDROID_MIN_API` (default 33) drives the manifests, `aapt2`/`d8` and the native clang triple, and must match `min_sdk` in `JniTools/translation-config.toml`; `ANDROID_API` (35) is the compile/target SDK. See BUILD.md "minSdk 33". Android compiles use `MOON_CC=scripts/android-cc/cc` with per-ABI `--target-dir` directories (`_build/android-arm64`, `_build/android-x86_64`, `_build/android-armv7`). `scripts/android-test.sh` runs `*_device_test.mbt` on `ANDROID_SERIAL` (default `emulator-5554`) in `--release` with CheckJNI enabled.

The Activity entry returns the UI thread. Blocking platform calls suspend on `CallBox` inside `@async` on a dedicated async thread (`start_async`), while UI mutations marshal back via `run_on_main`.

## Package READMEs

`JniTools` writes `<Pkg>/README.md` for every directory that contains a `*.generated.mbt` (`moon run JniGen --target native -- --readmes`, and again whenever that package is generated). Do not hand-edit those files.

## Do not (including loop bans)

- Call `JNIEnv` function pointers from `.mbt`.
- Hand-edit `generated/` or a package `README.md`.
- Put `-llog` / `-landroid` link flags in `moon.pkg` (they belong in `scripts/prebuild.py`).
- Use a Java API above minSdk 33 in `JniRuntime/java` or emitted bytecode; `./scripts/check-min-sdk.sh` enforces it. Bindings above minSdk are guarded by `@JniRuntime.require_api`; do not call `MemberCell`s for them without that guard.
- Treat a host-only debug test as acceptance for runtime changes. Device tests run under CheckJNI in `--release`.
- Loop `for p in …; moon check "$p"` or `for p in …; generate "$p"`. `jni-build.sh check` is ONE `moon check` process.
- Crawl Maven POMs from an agent REPL; use the local `JNI_ANDROIDX_DIRS` lockfile directories (`fetch-androidx.sh`).
- Run `ci.sh` in a watch/save loop or `rm -rf _build` to switch ABIs (`--target-dir` already isolates ABIs).

## Emitter & performance guardrails (ongoing development)

- **Write-if-changed & symlink preservation**: `JniTools` must only write `generated/<Pkg>/*`, `moon.pkg`, or `<Pkg>/README.md` when content differs, and must check `readlink` before touching `<Pkg>/*.generated.*` symlinks so warm `moon check` stays incremental.
- **`--release` Tools & stamps**: `scripts/jni-build.sh generate` runs `JniGen` with `moon run --target native --release` (default `-j 8`); keep `generated/.run-stamp` and `generated/.param-cache` intact.
- **Regression check**: After editing `scripts/{jni-build,ci,pack-sdk}.sh` or `JniTools/` emitters/caches, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --only jni --compare ../../mbt-platforms/.bench/after-opt.json`.
- **Integration sessions**: Follow R1–R18 strictly; keep machine-local paths/credentials out of this repo.
