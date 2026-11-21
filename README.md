# opraying/jni

MoonBit bindings to JNI and the Android SDK, for Android apps written in MoonBit without Kotlin or Java source.

## Platform requirements

- **Generate bindings**: macOS or Linux with MoonBit (`moon`) and `android.jar` (no `javac` required).
- **Build APKs & run device tests**: Android SDK (API 35), Android NDK, JDK 17 (for `d8`), and an emulator or device (`adb`).

## Quick Start

```bash
# Export Android SDK/NDK/JDK paths via your env script, then source env.sh
export JNI_ANDROID_ENV=/path/to/env-android.sh
source scripts/env.sh

# Scaffold a new JniUi app under examples/<name>
./scripts/new-app.sh my_app

# Build a multi-ABI APK (arm64-v8a + x86_64)
./scripts/jni-build.sh apk my_app

# Run host unit tests (no emulator required)
./scripts/jni-build.sh test
```

## Key packages

Each generated Java/Android package links to its page in the [Android reference](https://developer.android.com/reference).

| Package | Role | Reference |
| --- | --- | --- |
| [`JniRuntime`](JniRuntime/) | Hand-written C trampolines over `JNIEnv`, global-ref `JObject`, GIL, `CallBox`, `JWeak`, `with_local_frame`, subclass-stub dispatch, `ListenableFuture` / Kotlin `suspend` bridges | — |
| [`JniUi`](JniUi/) | Declarative widget tree diffed onto generated Android views (`column`, `row`, `text`, `button`, `edit`, `list`) | — |
| [`JavaLang`](JavaLang/README.md) | `java.lang.*` (`Object`, `CharSequence`, `StringBuilder`, …) | [java.lang](https://developer.android.com/reference/java/lang/package-summary) |
| [`AndroidApp`](AndroidApp/README.md) | `android.app.*` (`Activity`, `Application`, lifecycle helpers) | [android.app](https://developer.android.com/reference/android/app/package-summary) |
| [`AndroidWidget`](AndroidWidget/README.md) | `android.widget.*` (`TextView`, `Button`, `LinearLayout`, `ListView`, …) | [android.widget](https://developer.android.com/reference/android/widget/package-summary) |

## Examples

- [counter](examples/counter) — a button that adds one.
- [hello](examples/hello) — a 10k-row `ListView` with zero Kotlin/Java source.
- [notes](examples/notes) — notes that can be shared and survive a force-stop.
- [bench](examples/bench) — release JNI downcall microbenchmark (CheckJNI off).

## Documentation

- [BUILD.md](BUILD.md) — generating bindings, caches, multi-ABI builds, emulator CheckJNI tests, and SDK packaging.
- [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md) — classfile translator contract, type/nullability/overload rules, and host class bytecode emission.
- [AGENTS.md](AGENTS.md) — repository layout, conventions, and quality gates for contributors and agents.

## License

Apache-2.0. See [LICENSE](LICENSE).