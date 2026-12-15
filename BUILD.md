# Build & generate

How to regenerate Android/Java bindings, build multi-ABI APKs, run CheckJNI tests, and package the consumer SDK. For end-user Android applications, prefer **`mx`** (`opraying/xtool`: `mx pack -t android-arm64|android-universal [-f apk|aab]`, `mx run`, `mx dev`, `mx symbolize`) over repo-internal `pack-apk.sh`/`pack-aab.sh` scripts.
Translator internals: [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md).

## Two different jobs

| Job | Command surface | What it does | Where it runs |
| --- | --- | --- | --- |
| **Generate** | `./scripts/jni-build.sh generate …` / `moon run JniGen` | `android.jar` (or `.aar`) + `api-versions.xml` + SDK sources → `generated/<Pkg>/*.generated.mbt` + symlinks | macOS / Linux host (no `javac`) |
| **Compile / APK / Test** | `./scripts/jni-build.sh check\|test\|apk\|device-test` | Build **one** target's import closure, link Android `.so`, dex host classes, pack APK | Host (`check`/`test`) or Android NDK + emulator (`apk`/`device-test`) |

`moon test -p opraying/jni/JniRuntime --target native` compiles only `JniRuntime` and its test closure.
Link flags (`-lz` for `JniTools` on host; `-llog -landroid` for `JniRuntime` when `JNI_TARGET=android`) come from `scripts/prebuild.mbtx` (`--moonbit-unstable-prebuild`; pure MoonBit, run by `moon`, no node), never from `moon.pkg`.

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
| R16 | Example apps end to end (every online emulator) | `./scripts/jni-build.sh apk-smoke` / `./scripts/ci.sh --smoke` | **~2m** 5 apps × 2 emulators |
| R17 | Multi-ABI strict link + FFI prototype check | `./scripts/jni-build.sh check-abi` / `./scripts/ci.sh --abi` | **~21s** (x86_64 + armv7, warm) |
| R18 | Every package's device tests | `./scripts/jni-build.sh device-test --all` | **~6.5m** per emulator |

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

`./scripts/jni-build.sh device-test --all` runs every package that has a `*_device_test.mbt` (one `android-test.sh -p` per package, each capped at `JNI_DEVICE_TIMEOUT`, default 900 s), logs to `out/device-test-logs/all-<pkg>.log`, and prints `device-test --all: X ran, Y failed (pkgs)`. Do not edit `scripts/android-test.sh` while it runs: bash reads the script as it executes.

### Example apps end to end (`apk-smoke`)

`./scripts/jni-build.sh apk-smoke [-s SERIAL]... [--no-build] [--timeout SECS] [example ...]` builds `hello counter notes abort bench` with `android-apk.sh` (bounded by `timeout`), then on every online emulator: turns CheckJNI on, installs, clears logcat, launches the launcher activity and drives it through `uiautomator` / `input`:

| Example | Scenario |
| --- | --- |
| `hello` | title and row 0 shown, two swipes dismiss row 0 |
| `counter` | three taps on `+` show `3` |
| `notes` | type `smokenote`, tap add: the row appears and the draft clears |
| `abort` | the MoonBit panic reaches `jni-mbt : abort` and `Fatal signal 6` (expected crash) |
| `bench` | 20000 iterations finish with `bench-done` |

Each app fails on `FATAL EXCEPTION`, `JNI DETECTED ERROR`, `UnsatisfiedLinkError`, ANR, `Fatal signal` or a MoonBit abort in its own process log (except `abort`), on a missing `Xcheck:jni` line, or if the process died. Results go to `out/apk-smoke/summary.txt`. Wave 9: 10/10 on API 35 (LabPlay35) and API 33 (JniApi33). It caught a real bug: `JniUi` did not clear an `EditText` when a rerender set the text back to the last rendered value (the notes draft).

## minSdk 26 (Java, native and bindings)

APKs declare `minSdkVersion 26` (Android 8.0); `targetSdkVersion` stays at the compile SDK (`ANDROID_API`, 35). `ANDROID_MIN_API` (default 26, `scripts/env.sh`) is the one knob: `pack-apk.sh` passes it to `aapt2 --min-sdk-version` and `d8 --min-api` (also the androidx bundle, whose cache key includes it), the example manifests and `new-app.sh` declare it, and `JniTools/translation-config.toml` `min_sdk` must match it.

- **Native code** is compiled for `ANDROID_MIN_API`, not the compile SDK: `scripts/android-cc/cc` picks the `<triple>${ANDROID_MIN_API}-clang` driver, so the `.so` never references libc symbols newer than the minimum. moon hashes the compiler argv, not the triple, so the Android scripts call `jni_android_target_dir`, which empties an Android `--target-dir` whose `.ndk-api` stamp names another level (one full rebuild, about 20 s).
- **Java and generated bytecode** (`JniRuntime/java`, the `JniHostGen` classes, every `[subclass]` stub) may only use APIs at or below the minimum: `d8 --min-api` does not reject newer ones. `./scripts/check-min-sdk.sh` (step 4 of `ci.sh`) compiles/emits those classes and checks every platform class, method and field they reference against `api-versions.xml` (about 2 s); without `JNI_ANDROID_ENV` it only runs a source denylist keyed by API level.
- **Generated bindings** above the minimum (`since` > `min_sdk` in `api-versions.xml`, for example `ArrayList.addLast`, API 35) carry `/// Since API N` and start with `@JniRuntime.require_api(N)`: on an older device they raise `JniError::Exception(UnsupportedOperationException "requires API N, device is M")` instead of aborting on a missing method. The check reads a cached `android_get_device_api_level()`; see TRANSLATOR.md for its cost. Each such member also has `<member>_available() -> Bool`, which is `@JniRuntime.api_available(N)`: the same comparison, so `if T::m_available() { t.m() }` never takes the raise path.

To run the device suite on the minimum: `sdkmanager "system-images;android-33;google_apis;arm64-v8a"`, create an AVD, boot it on another port (`-port 5556`), and pass `ANDROID_SERIAL=emulator-5556` to `scripts/android-test.sh`.

## Multi-ABI `--target-dir` isolation

`scripts/android-cc/cc` selects the NDK clang triple from `ANDROID_ABI`. Because `moon` hashes argv rather than environment variables, sharing a single `_build` directory across ABIs would silently link objects of the wrong ELF architecture.

Each ABI therefore uses a dedicated `--target-dir`:

| `ANDROID_ABI` | `--target-dir` | Notes |
| --- | --- | --- |
| `arm64-v8a` | `_build/android-arm64` | Primary 64-bit ARM slice |
| `x86_64` | `_build/android-x86_64` | 64-bit x86 emulator slice |
| `armeabi-v7a` | `_build/android-armv7` | 32-bit ARM (ILP32: 32-bit pointers, `long`, `size_t`) |

`scripts/android-cc/cc` refuses to compile if the output path disagrees with `ANDROID_ABI`. `scripts/android-apk.sh` builds all slices in `ANDROID_ABIS` (default `arm64-v8a x86_64 armeabi-v7a`), strips each `.so`, and packs them into `lib/<abi>/` inside the APK.

`./scripts/jni-build.sh check-abi [ABI ...]` (R17, `ci.sh --abi`) is the gate for slices that cannot run here. Per ABI it builds the `JniRuntime` device tests, links them with `-Wl,--no-undefined` (`android-test.sh --abi ABI --build-only`), checks the ELF class and machine, and recompiles every `JniRuntime/*.c` for the ABI with moonc's prototypes for the `jni_*` externs force-included. A conflicting type is an FFI mismatch that LP64 hides (a MoonBit `Int64` for a 32-bit pointer or `long`). The JNI-facing code passes pointers as `intptr_t`/`uint64_t` and `jvalue` slots as little-endian `Int64`, so the 32-bit slice needs no special cases. Wave 9 result: x86_64 and armeabi-v7a link with 113 prototypes matching. `hello` stripped `.so` sizes are 195,592 bytes (arm64-v8a), 180,984 (x86_64) and 141,108 (armeabi-v7a).

What runs where: only arm64-v8a runs on an Apple-silicon host. The x86_64 AVD (`LabX64`) does not start (`Avd's CPU Architecture 'x86_64' is not supported by the QEMU2 emulator on aarch64 host`). The arm64 system images are 64-bit only (`ro.product.cpu.abilist32` is empty), so armeabi-v7a cannot run either. Running those slices needs an x86_64 Linux/Windows host with KVM/HAXM, or a 32-bit-capable device.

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

## Runtime overhead (benchmarks)

`./scripts/android-bench.sh [iters]` (`jni-build.sh bench`) builds `examples/bench`, runs it once with CheckJNI off, and prints `ns per op`. Each MoonBit row runs an untimed warmup of `iters` and then reports the best of 3 timed runs of `iters`. Java-side loops time themselves over 4 rounds and drop the first. The C rows (`c.*`, `gil.*`) come from `examples/bench/entry.c`. Below is run 2 of 2 back to back, `iters` = 1,000,000, release, arm64-v8a emulators (swiftshader) on an M-series Mac. Expect ±30% noise between runs. The API 33 image was busier (just booted, sharing the host), so read its column as an upper bound.

| Row | What | API 35 | API 33 |
| --- | --- | ---: | ---: |
| `ffi.empty_extern` | MoonBit → C call, no JNI | 1.3 | 1.3 |
| `c.bare` | `CallStaticIntMethodA` from C, no wrapper | 17–36 | 16–49 |
| `call.static ()I` | `MemberCell::invoke_static_int` | 21.6 | 67 |
| `call.instance_final ()I` / `virtual_override` / `interface` | instance dispatch kinds | 28.2 / 27.7 / 34.0 | 72 / 71 / 66 |
| `call.args_reuse (I)V` / `args_alloc` | `borrow_args` vs a fresh `Args::make` | 33.9 / 114.7 | 63 / 123 |
| `call.prims (IJDF)I` | 4 primitive args | 37.0 | 71 |
| `call.object_arg (Object)V` | one `JObject` arg + `keepalive` | 33.4 | 67 |
| `call.generated Object.hashCode` | a generated binding | 29.9 | 61 |
| `ref.object_return ()Object` | returns a `JObject`: local → global ref + finalizer | 143 | 199 |
| `ref.object_return_in_local_frame` | same, inside `with_local_frame` | 107 | 148 |
| `ref.weak_new_upgrade` | `WeakRef` new + upgrade | 207 | 279 |
| `ref.peak_extra_globals` / `leaked_globals` | GlobalRef churn over 1M returns | 1 / 0 | 1 / 0 |
| `str.to_java` 16 / 1024 chars | `String` → `JObject` | 160 / 1502 | 222 / 1340 |
| `str.from_java` 16 / 1024 chars | `jstring` → `String` | 68 / 414 | 105 / 464 |
| `upcall.proxy Runnable.run` | Java → MoonBit via `Proxy` handler | 362 | 397 |
| `upcall.stub OnClickListener.onClick` | Java → MoonBit via a generated `[subclass]` stub | 438 | 555 |
| `upcall.adapter BaseAdapter.getCount` | Java → MoonBit via `MbtAdapter` native method | 63 | 75 |
| `upcall.java_baseline` | the same Java loop calling Java | 1.0 | 0.6 |
| `gil.release_restore_pair` | unlock+lock around a downcall, no callbacks alive | 4.0 | 4.4 |
| `gil.release_restore_pair gil-on` | same once a callback/proxy exists | 38.9 | 39.3 |
| `gil.hold_unhold_pair` | upcall entry/exit lock pair | 5.1 | 5.0 |
| `call.static ()I gil-on` | `call.static` once callbacks exist | 47.1 | 63 |

Where the time goes: a static downcall is about 5 ns over bare JNI. Once any callback or proxy is alive, the GIL unlock+lock pair adds about 25–35 ns per downcall (a raw pthread pair alone measured 10–23 ns, and an atomic xchg+cas 13–21 ns, so a lighter lock does not help; only lending the lock across nested downcalls would). Object returns cost about 110 ns over a primitive return for the global ref and the finalizer. Upcalls through a proxy or stub cost about 360–440 ns: a global ref for `this`, the handler key and an `Object[]` of boxed arguments. The adapter's direct native method costs about 63 ns.

### Optimized: `String` arguments and returns (wave 9)

Before, a `String` argument became a `JObject` (`NewString`, `NewGlobalRef`, delete local, finalizer, `DeleteGlobalRef`), and a `String` return went local → global `JObject` → `String`. Now generated bindings pass a local ref (`Args::set_string` / `set_string_opt`, freed by `Args::drop_locals` right after the call) and read returns straight from the local ref (`MemberCell::invoke_string` / `invoke_static_string`: `GetStringRegion` + `DeleteLocalRef`). No global ref, no finalizer, no `keepalive` for those slots.

| Row (API 35, ns/op) | Before | After |
| --- | ---: | ---: |
| `(String)V` 16 chars (`str.arg_convert` → `str.arg_local`) | 208–233 | 108–118 |
| `()String` 16 chars (`str.return_jobject` → `str.return_local`) | 209–217 | 106–111 |
| generated `Integer.parseInt(String)` | 210–212 | 109–113 |
| generated `Integer.toString(int)` | 217–221 | 109–111 |

The "before" binding numbers come from regenerating with the previous emitter (schema 8a-4). `JniRuntime/string_device_test.mbt` checks that 100k `set_string` calls leave no locals or globals behind.

Not optimized (open): the GIL pair once callbacks exist (needs a lent/biased lock design), the stub upcall path (`this` promotion, `Object[]` boxing) and `JObject` returns (a borrowed-local return type would change the public API).

### Binary size per package

`python3 scripts/so-size.py LIB.so` attributes the symbol sizes of an unstripped `.so` to packages by demangling MoonBit symbol paths. Build with `JNI_STRIP=0 ANDROID_ABIS=arm64-v8a ./scripts/android-apk.sh <example>`. moonc compiles the whole program, so a package's row is only what the app uses. Bytes in arm64-v8a symbols:

| Package | hello | counter | notes | bench |
| --- | ---: | ---: | ---: | ---: |
| other C (NDK libunwind, static runtime helpers) | 57,313 | 57,313 | 57,337 | 58,033 |
| JniRuntime C (`jni_*`) | 40,840 | 40,840 | 40,840 | 49,745 |
| MoonBit runtime C | 28,273 | 32,285 | 33,477 | 30,517 |
| JniUi | — | 21,280 | 21,592 | — |
| moonbitlang/core | 2,480 | 6,768 | 7,560 | 5,896 |
| JniRuntime (MoonBit) | 3,132 | 6,092 | 6,436 | 4,620 |
| the example itself | 5,724 | 2,124 | 5,816 | 5,828 |
| AndroidWidget / AndroidView / AndroidApp | 2,124 / 168 / 916 | 3,380 / 2,128 / 1,180 | 3,380 / 2,068 / 1,188 | — / 572 / — |
| **unstripped file / stripped file** | 554,536 / 195,592 | 614,144 / — | 625,080 / — | 584,896 / — |

Generated binding packages cost about 100–200 bytes per member an app calls (a `MemberCell` and a small wrapper). The fixed cost is the runtime: about 126 KB of C plus the MoonBit runtime.

## API snapshots & CI gate

```bash
# Full local CI gate (host tests + symlink/import check + 0-warning check + minSdk API check)
./scripts/ci.sh

# Save / diff public interfaces across */pkg.generated.mbti
./scripts/api-snapshot.sh save
./scripts/api-snapshot.sh diff
```
