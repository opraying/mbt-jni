# opraying/jni

MoonBit bindings to JNI and the Android SDK for `native` targets. Applications are written in MoonBit without Kotlin or Java source files; `JniRuntime` manages JNI global/local references, a scoped GIL, exception bridging, lifecycle hooks, and native Android media/sensor primitives, while SDK packages provide generated Java/Android/AndroidX bindings and typed overlays.

## Supported Targets & Environment

- **Target**: `native` (Android `arm64-v8a`, `x86_64`, `armeabi-v7a`; host stubs also link for non-device checks).
- **Target selection**: Set `MBT_TARGET` (`android*`) or `JNI_TARGET=android` so module prebuild attaches `-Wl,--gc-sections -llog -landroid` to `opraying/jni/JniRuntime`.
- **Android API floor**: Baseline minSdk 26 (`@JniRuntime.api_available` / `@JniRuntime.require_api` guard newer APIs).

## Packages

`opraying/jni` ships 249 consumer packages:

- **Core Runtime & UI**: `JniRuntime` (`JObject`, `JLocal`, `JWeak`, `JniError`, `Life`, `CallBox`, `AAudioInputStream`, `AAudioOutputStream`, `NativeMediaCodec`, `NativeWindow`, `SensorStream`, `WorkerPool`), `JniEncode` (`JType`, `MethodDesc`), `JniUi` (declarative `Node` tree and `Mount`), `JniHarness`
- **Java Standard Library**: `JavaLang`, `JavaLangAnnotation`, `JavaLangInvoke`, `JavaLangRef`, `JavaLangReflect`, `JavaIo`, `JavaMath`, `JavaNet`, `JavaNio*`, `JavaUtil*`
- **Android SDK**: `Android`, `AndroidApp`, `AndroidContent`, `AndroidContentPm`, `AndroidContentRes`, `AndroidDatabase*`, `AndroidGraphics*`, `AndroidHardware*`, `AndroidLocation*`, `AndroidMedia*`, `AndroidNet*`, `AndroidOs*`, `AndroidText*`, `AndroidUtil`, `AndroidView*`, `AndroidWebkit`, `AndroidWidget`, `AndroidWindow`
- **AndroidX & Material**: `AndroidxActivity*`, `AndroidxAppcompat*`, `AndroidxCore*`, `AndroidxFragment*`, `AndroidxLifecycle*`, `AndroidxRecyclerviewWidget`, `AndroidxWear*`, `AndroidxWebkit*`, `AndroidxWork*`, `ComGoogleAndroidMaterial*`, `ComAndroidBillingclientApi`

## Usage

Add `opraying/jni` to `moon.mod`:

```json
{
  "deps": {
    "opraying/jni": "0.1.15"
  }
}
```

Register an Android Activity entry point in MoonBit:

```moonbit
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("written in moonbit")
  let title = @AndroidWidget.TextView::new(activity)
  title.set_text("hello, jni")
  title.set_text_size(24.0)

  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)
  layout.add_view(title)
  activity.set_content_view(layout)
}

fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build))
}
```

## Runtime & Platform Notes

- **Ownership & Local Frames**: Generated classes implement `@JniRuntime.JavaObject` backed by JNI global references managed by MoonBit RC. When allocating many transient local references (`JLocal`), wrap loops in `@JniRuntime.with_local_frame(capacity, ...)` to avoid overflowing the JVM local reference table.
- **Exceptions & API Guards**: Checked Java exceptions raise `@JniRuntime.JniError`. Guard APIs above minSdk 26 with `@JniRuntime.require_api(level)` or `@JniRuntime.api_available(level)` so unsupported calls fail cleanly with `JniError`.
- **UI Thread & Real-Time Audio**: Do not block the Android UI thread; offload blocking JNI work with `@JniRuntime.run_blocking` / `@JniRuntime.run_async` and marshal UI mutations back via `@JniRuntime.dispatch_main` or `MainThreadMarker`. Never enter the MoonBit GIL from real-time audio threads (`@JniRuntime.is_realtime_thread()`).
- **App Building & Packaging (`mx`)**: For end-user Android apps (16 KiB-aligned `.apk`, zero-Gradle `.aab`, `android-universal` multi-ABI bundles, custom `AndroidManifest.xml` XML AST merge, `adb` deploy, live restart, and crash symbolization), declare `mbt-app.toml` and use **`mx`** (`opraying/xtool`: `mx pack -t android-arm64|android-universal [-f apk|aab]`, `mx run -t android-arm64`, `mx dev -t android-arm64`, `mx symbolize`, `mx check`).

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) for release notes and [LICENSE](LICENSE) for license details (Apache-2.0).
