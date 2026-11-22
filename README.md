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

# Scaffold a new AndroidWidget counter app under examples/<name>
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
| [`JniRuntime`](JniRuntime/) | Hand-written C trampolines over `JNIEnv`, global-ref `JObject`, GIL, `CallBox`, `JWeak`, `WeakRef`, `Subscription`, `MainThreadMarker`, `dispatch_main`, async helpers, subclass-stub dispatch, `ListenableFuture` / Kotlin `suspend` bridges | — |
| [`JniUi`](JniUi/) | Declarative widget tree diffed onto generated Android views (`column`, `row`, `text`, `button`, `edit`, `list`) | — |
| [`JavaLang`](JavaLang/README.md) | `java.lang.*` (`Object`, `CharSequence`, `StringBuilder`, …) | [java.lang](https://developer.android.com/reference/java/lang/package-summary) |
| [`AndroidApp`](AndroidApp/README.md) | `android.app.*` (`Activity`, `Application`, `run_app`, `life`) | [android.app](https://developer.android.com/reference/android/app/package-summary) |
| [`AndroidWidget`](AndroidWidget/README.md) | `android.widget.*` (`TextView`, `Button`, `LinearLayout`, `ListView`, `on_text_changed`, `on_checked_change`, …) | [android.widget](https://developer.android.com/reference/android/widget/package-summary) |

## Habits

Everyday patterns aligned across the MoonBit platform bindings (compiled in [examples/habits](examples/habits)):

- **Window & view**: `@AndroidApp.run_app(on_create=fn(activity) { ... })` with `@AndroidWidget.TextView::new(activity)` and `activity.set_content_view(view)`.
- **Button clicks & listeners**: `button.on_click(fn(_v) { ... })`, `filter.on_text_changed(fn(_et, s) { ... })`, and `cb.on_checked_change(...)` return `@JniRuntime.Subscription` (`sub.cancel()` detaches the listener).
- **Async + blocking Java I/O**: Run blocking Java I/O on a JVM worker thread inside `@JniRuntime.run_blocking(fn() { ... })`, drive loops with `@JniRuntime.run_async(async fn() { ... })`, bound waits with `with_timeout_ms` / `with_timeout`, and hop back to UI with `@JniRuntime.dispatch_main` / `MainThreadMarker::run_on_main_async`.
- **Files**: `@JavaNioFile.Files::read_all_bytes(@JavaNioFile.Path::from_string(path)).to_bytes()` (and `@JavaNet.URL::new(url).open_connection().input_stream().read_all_bytes().to_bytes()`).
- **Callbacks & subclasses**: Single-method interfaces use `View_OnClickListener::implement(fn(_v) { ... })`; multi-method interfaces / classes use `<C>Impl` traits + `C::from_impl`.

## Errors

Checked Java exceptions and runtime failures raise `@JniRuntime.JniError` (`Exception(JObject)` / `Missing`):

- Inspect via `e.message()`, `e.domain()` (Java exception class name), `e.code()`, `e.throwable()`.
- Classify via `e.is_unavailable()` (`@JniRuntime.require_api` / API-level guard), `e.is_timeout()` (`TimeoutException`, `SocketTimeoutException`, `with_timeout`), and `e.is_cancelled()` (`CancellationException` or cancelled MoonBit task).
- Platform APIs newer than the minSdk 33 floor document `/// Since: Android <ver> (API <N>) (floor API 33); older devices raise JniError (is_unavailable()).` and ship a matching `*_available() -> Bool` companion.

## Examples

- [counter](examples/counter) — imperative `@AndroidApp.run_app` + `AndroidWidget` button counter using `on_click`.
- [counter_ui](examples/counter_ui) — declarative `JniUi` button counter.
- [hello](examples/hello) — a 10k-row `ListView` with zero Kotlin/Java source.
- [notes](examples/notes) — notes that can be shared and survive a force-stop.
- [showcase](examples/showcase) — `ListView` + `EditText` filter (`on_text_changed`) + `run_blocking` fetch + API availability check.
- [habits](examples/habits) — compiled §3 cross-platform habit snippets.
- [bench](examples/bench) — release JNI downcall microbenchmark (CheckJNI off).

## Documentation

- [BUILD.md](BUILD.md) — generating bindings, caches, multi-ABI builds, emulator CheckJNI tests, and SDK packaging.
- [JniTools/TRANSLATOR.md](JniTools/TRANSLATOR.md) — classfile translator contract, type/nullability/overload rules, and host class bytecode emission.
- [AGENTS.md](AGENTS.md) — repository layout, conventions, and quality gates for contributors and agents.

## License

Apache-2.0. See [LICENSE](LICENSE).