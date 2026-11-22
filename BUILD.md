# Build & generate

How to regenerate Android/Java bindings, build multi-ABI APKs, run CheckJNI tests, and package the consumer SDK.
Translator internals: [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md).

## Two different jobs

| Job | Command surface | What it does | Where it runs |
| --- | --- | --- | --- |
| **Generate** | `./scripts/jni-build.sh generate …` / `moon run JniGen` | `android.jar` (or `.aar`) + `api-versions.xml` + SDK sources → `generated/<Pkg>/*.generated.mbt` + symlinks | macOS / Linux host (no `javac`) |
| **Compile / APK / Test** | `./scripts/jni-build.sh check\|test\|apk\|device-test` | Build **one** target's import closure, link Android `.so`, dex host classes, pack APK | Host (`check`/`test`) or Android NDK + emulator (`apk`/`device-test`) |

`moon test -p opraying/jni/JniRuntime --target native` compiles only `JniRuntime` and its test closure.
Link flags (`-lz` for `JniTools` on host; `-llog -landroid` for `JniRuntime` when `JNI_TARGET=android`) come from `scripts/prebuild.py` (`--moonbit-unstable-prebuild`), never from `moon.pkg`.

## Unified CLI & forced recipes (`scripts/jni-build.sh`)

| # | Situation | Command | Measured wall (this machine) |
| --- | --- | --- | --- |
| R1 | Inner loop (one package) | `./scripts/jni-build.sh generate <Pkg> --with-deps` then `./scripts/jni-build.sh check` | **~1.22s** force / **~0.66s** warm |
| R2 | Regenerate default Android set | `./scripts/jni-build.sh generate -j 8` then `./scripts/jni-build.sh check` | **~0.66s** stamp-hit / **~2.01s** cold-stamp (release) |
| R3 | Whole-module 0-warning check (1 moon process) | `./scripts/jni-build.sh check` | **~1.97s** warm (named subset: **~0.1s**) |
| R4 | Host unit tests (`JniEncode`, `JniTools`, `JniRuntime`) | `./scripts/jni-build.sh test` | **~1.46s** |
| R5 | Tree / symlink / import invariants | `./scripts/check-tree.sh` | ~0.2s |
| R6 | PR / release gate (once; add `--device` for emulator) | `./scripts/ci.sh` | **~2.0s** host |
| R7 | Consumer SDK tarball | `./scripts/jni-build.sh pack --check` | **~5.13s** |
| R8 | Multi-ABI APK (after `source scripts/env.sh`) | `./scripts/jni-build.sh apk <example>` | — |
| R9 | Emulator CheckJNI device tests | `./scripts/jni-build.sh device-test` / `./scripts/ci.sh --device` | — |
| R10 | androidx bindings (`JNI_ANDROIDX_DIRS` populated) | `./scripts/gen-androidx.sh -j 8` | — |
| R14 | Ignore generate stamp | `./scripts/jni-build.sh generate … --force` | **~2.01s** full / **~1.22s** 1 pkg |
| R15 | Refresh package READMEs only | `moon run JniGen --target native -- --readmes` | — |

Extra verbs: `./scripts/jni-build.sh bench`, `./scripts/jni-build.sh build <path>`, `./scripts/jni-build.sh run <path>`.

## androidx / Material

The androidx bindings are generated from local Maven artifacts, not vendored:

```bash
# JNI_ANDROIDX_DIRS: colon-separated artifact directories (.aar/.jar + -sources.jar),
# direct dependencies first. Default: ../../mbt-platforms/deps/androidx and
# ../../mbt-platforms/deps/androidx-transitive relative to the repo root.
./scripts/gen-androidx.sh            # the default package set (after the platform run)
./scripts/gen-androidx.sh AndroidxWork AndroidxLifecycle
```

The default set: `androidx.core.{app,content,view,graphics,widget,os}`, `androidx.appcompat.{app,widget}`, `androidx.activity` (+ `result`, `result.contract`), `androidx.fragment.app`, `androidx.lifecycle`, `androidx.recyclerview.widget`, `androidx.constraintlayout.widget`, `androidx.viewpager2.{widget,adapter}`, `androidx.webkit`, `androidx.work`, and Material `button`, `snackbar`, `textfield`, `floatingactionbutton`, `appbar`, `card`, `bottomnavigation`, `tabs`. Everything else they mention (`kotlin.*`, `kotlinx.coroutines.*`, other androidx packages) becomes a name-only shell package. Kotlin handling is described in [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md#kotlin-compiled-classes-androidx).

### Subclass stubs

`[subclass]` entries in `JniTools/translation-config.toml` generate Java stubs
(`mbt.sub.<class>`) that forward to MoonBit traits (see `JniTools/TRANSLATOR.md`).
`generate` writes their specs to `generated/stubs/*.stub`; `pack-apk.sh` passes
them to `JniHostGen` (`JNI_STUBS`) and dexes the classes. Add an entry and
regenerate to subclass another class; a manifest can name a stub
(`mbt.sub.androidx.appcompat.app.AppCompatActivity`) once MoonBit registers its
factory.

### APKs with androidx

`JNI_PACK_ANDROIDX=1 scripts/pack-apk.sh ...` (and `scripts/android-test.sh` for `Androidx*` / `ComGoogleAndroidMaterial*` packages, or with `--androidx`) packs the same artifacts:

1. `scripts/androidx_bundle.py` (cached in `out/androidx-bundle`, rebuilt when an artifact changes): merges every class jar (aar `classes.jar` + `libs/*.jar`) first-wins into one jar (the transitive set carries older duplicates of some KMP modules: 199 shadowed classes), dexes it once with `d8 --release --min-api $ANDROID_MIN_API` (2 dex files, about 30 s cold), compiles each aar's `res/` with `aapt2 compile`, collects the aar manifest packages, their permissions and `<application>` components (the androidx.startup provider with its merged initializer `meta-data`, WorkManager's services and receivers, ...), and `META-INF/services` entries.
2. Per APK: `scripts/androidx_manifest.py` merges those components into the app manifest (`${applicationId}` substituted); `aapt2 link` takes the compiled resources as overlays (direct dependencies win) with `--extra-packages` for every aar package and `--java`, so each library gets its `R` class; the app's Java is compiled against the merged jar and dexed; the `R` classes (about 10 MB of class files, one per aar package) are compiled and dexed apart and cached in `out/androidx-bundle/rdex/<sha of the R sources>`, so they are rebuilt only when the resources or the manifest package change; the APK holds the app dex, then the `R` dex files, then the bundle dex files. Packing the device-test APK takes about 6 s with the `R` dex cached, down from about 14.5 s.

The device-test harness adds `examples/device-test/androidx/AndroidManifest.xml`, which declares the `AppCompatActivity` subclass stub (`mbt.sub.androidx.appcompat.app.AppCompatActivity`) with `Theme.MaterialComponents.Light.NoActionBar`; the activity, the `ViewModel`, the `Worker` and the listeners the tests use are MoonBit implementations (`[subclass]`), with no Java source.

### Futures and Kotlin suspend functions

`JniRuntime/future.mbt` (usable once androidx is packed):

- `future_on_done(future, f)`: Guava `ListenableFuture.addListener` with a direct executor; `f` runs on the completing thread (at once if the future is done).
- `future_get(future, timeout_ms)`: `Future.get(timeout, MILLISECONDS)` with the JNI lock released; `TimeoutException`, `ExecutionException` and `CancellationException` raise `JniError::Exception`. `future_done` is `isDone()`.
- `future_await(future)`: the same from an `@async` task (suspends the task, not the thread).
- `call_suspend(call, timeout_ms)` / `await_suspend(call)`: call a Kotlin `suspend` function through its JVM form (the last parameter is a `Continuation`). `call` gets the continuation (a proxy with `EmptyCoroutineContext`) and returns what the JVM call returned; `COROUTINE_SUSPENDED` waits for `resumeWith`, `Result.Failure` and synchronous throws raise `JniError::Exception`, a timeout raises `Missing`. Do not block the main thread on work that needs it.

There is no generated `suspend` binding: the call goes through `lookup_member` with the JVM descriptor (see `AndroidxWork/future_device_test.mbt`).

## Caching (`generated/`, gitignored)

`JniTools` avoids redundant jar parsing and source scanning via two caches under `generated/`:

| Cache | Key | Bust when |
| --- | --- | --- |
| `generated/.run-stamp` | `android.jar` fingerprint + `emit_schema` + `translation-config.toml` key + CLI args | Jar upgrade, config edit, or `emit_schema` bump in `JniTools/generate.mbt` |
| `generated/.param-cache` | SDK sources directory fingerprint (`jni_sources_fp`) | Android SDK sources upgrade or deletion |

When `generated/.run-stamp` matches, `generate` exits in milliseconds without re-opening `android.jar`. Pass `--force` to `./scripts/jni-build.sh generate` (R14) to ignore `generated/.run-stamp` without touching `generated/.param-cache`.

## Host tests vs Android emulator CheckJNI tests

- **Host tests** (`./scripts/jni-build.sh test` / `./scripts/ci.sh`) run pure MoonBit tests in `opraying/jni/JniEncode`, `opraying/jni/JniTools`, and `opraying/jni/JniRuntime`. On host, Android-only C trampolines compile via `#ifdef __ANDROID__` stubs so `moon check` and `moon test` link without the NDK.
- **Device tests** (`./scripts/android-test.sh` / `./scripts/jni-build.sh device-test`) build `*_device_test.mbt` in `--release` (matching `android-apk.sh`), link `libmbt_device.so`, pack a debuggable test APK with `debug.checkjni=1`, and run each test file on `ANDROID_SERIAL` (default `emulator-5554`). Pass `--debug` to enable JNI call counting (`JNI_COUNT=1`).

`scripts/android-test.sh -p <pkg> --repeat N [file.mbt ...]` reruns the files N times (a fresh app process each round) after one build and install; use it for flake soaks.

## minSdk 33 (Java, native and bindings)

APKs declare `minSdkVersion 33` (Android 13); `targetSdkVersion` stays at the compile SDK (`ANDROID_API`, 35). `ANDROID_MIN_API` (default 33, `scripts/env.sh`) is the one knob: `pack-apk.sh` passes it to `aapt2 --min-sdk-version` and `d8 --min-api` (also the androidx bundle, whose cache key includes it), the example manifests and `new-app.sh` declare it, and `JniTools/translation-config.toml` `min_sdk` must match it.

- **Native code** is compiled for `ANDROID_MIN_API`, not the compile SDK: `scripts/android-cc/cc` picks the `<triple>${ANDROID_MIN_API}-clang` driver, so the `.so` never references libc symbols newer than the minimum. moon hashes the compiler argv, not the triple, so the Android scripts call `jni_android_target_dir`, which empties an Android `--target-dir` whose `.ndk-api` stamp names another level (one full rebuild, about 20 s).
- **Java and generated bytecode** (`JniRuntime/java`, the `JniHostGen` classes, every `[subclass]` stub) may only use APIs at or below the minimum: `d8 --min-api` does not reject newer ones. `./scripts/check-min-sdk.sh` (step 4 of `ci.sh`) compiles/emits those classes and checks every platform class, method and field they reference against `api-versions.xml` (about 2 s); without `JNI_ANDROID_ENV` it only runs a source denylist keyed by API level.
- **Generated bindings** above the minimum (`since` > `min_sdk` in `api-versions.xml`, for example `ArrayList.addLast`, API 35) carry `/// Since API N` and start with `@JniRuntime.require_api(N)`: on an older device they raise `JniError::Exception(UnsupportedOperationException "requires API N, device is M")` instead of aborting on a missing method. The check reads a cached `android_get_device_api_level()`; see TRANSLATOR.md for its cost.

To run the device suite on the minimum: `sdkmanager "system-images;android-33;google_apis;arm64-v8a"`, create an AVD, boot it on another port (`-port 5556`), and pass `ANDROID_SERIAL=emulator-5556` to `scripts/android-test.sh`.

## Multi-ABI `--target-dir` isolation

`scripts/android-cc/cc` selects the NDK clang triple from `ANDROID_ABI`. Because `moon` hashes argv rather than environment variables, sharing a single `_build` directory across ABIs would silently link objects of the wrong ELF architecture.

Each ABI therefore uses a dedicated `--target-dir`:

| `ANDROID_ABI` | `--target-dir` | Notes |
| --- | --- | --- |
| `arm64-v8a` | `_build/android-arm64` | Primary 64-bit ARM slice |
| `x86_64` | `_build/android-x86_64` | 64-bit x86 emulator slice |
| `armeabi-v7a` | `_build/android-armv7` | 32-bit ARM (best-effort; skipped if LP64 backend fails) |

`scripts/android-cc/cc` refuses to compile if the output path disagrees with `ANDROID_ABI`. `scripts/android-apk.sh` builds all slices in `ANDROID_ABIS` (default `arm64-v8a x86_64 armeabi-v7a`), strips each `.so`, and packs them into `lib/<abi>/` inside the APK.

## Consumer SDK packaging

External MoonBit projects consume `opraying/jni` as a pre-generated source SDK without needing `JniTools` or `android.jar`:

```bash
# Pack _release/jni-<version>.tar.gz (keeps package symlinks into generated/)
./scripts/pack-sdk.sh

# Pack with dereferenced symlinks (for environments without symlink support)
./scripts/pack-sdk.sh --dereference

# Verify end-to-end in an isolated temp workspace (no JniTools, no android.jar)
./scripts/test-sdk-consumer.sh
```

`.moonignore` mirrors this layout for `moon package` / `moon publish`: it excludes `_cache/`, `_build/`, `_release/`, `out/`, `*.keystore`, `JniTools/`, `JniGen/`, `JniHostGen/`, and `examples/`, while explicitly re-including `!/generated/`, `!/generated/**`, and `!**/*.generated.mbt`.

## API snapshots & CI gate

```bash
# Full local CI gate (host tests + symlink/import check + 0-warning check + minSdk API check)
./scripts/ci.sh

# Save / diff public interfaces across */pkg.generated.mbti
./scripts/api-snapshot.sh save
./scripts/api-snapshot.sh diff
```
