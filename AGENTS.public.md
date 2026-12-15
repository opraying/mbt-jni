# opraying/jni — Consumer Guide

## Architecture

`opraying/jni` provides native JNI bindings and Android SDK wrappers without requiring Kotlin or Java application sources. `JniRuntime` owns C trampolines over `JNIEnv`, global/local/weak reference management (`JObject`, `JLocal`, `JWeak`), `JniError` exception bridging, Activity lifecycle registration (`Life`), async suspension (`CallBox`, `run_blocking`), and NDK primitives (`AAudioOutputStream`, `NativeMediaCodec`, `NativeWindow`). Generated Java/Android/AndroidX packages sit on top with typed MoonBit overlays, while `JniUi` adds a declarative view layer.

## Packages

- Core runtime & helpers: `JniRuntime`, `JniEncode`, `JniUi`, `JniHarness`
- Java stdlib: `JavaLang`, `JavaIo`, `JavaMath`, `JavaNet`, `JavaNio*`, `JavaUtil*`
- Android SDK: `AndroidApp`, `AndroidContent`, `AndroidGraphics*`, `AndroidHardware*`, `AndroidMedia*`, `AndroidOs*`, `AndroidView*`, `AndroidWidget`, `AndroidWindow`
- AndroidX & Material: `AndroidxActivity*`, `AndroidxAppcompat*`, `AndroidxCore*`, `AndroidxLifecycle*`, `AndroidxRecyclerviewWidget`, `AndroidxWear*`, `ComGoogleAndroidMaterial*`

## Common Usage Patterns

```moonbit
fn build(activity : @AndroidApp.Activity) -> Unit {
  let mount = @JniUi.mount(
    activity,
    @JniUi.column("root", [
      @JniUi.text("Hello Android", key="title"),
      @JniUi.button("Ping", fn() { println("clicked") }, key="btn"),
    ]),
  )
  let _ = mount
}

fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build))
}
```

- Guard newer SDK calls with `@JniRuntime.require_api(33)` (raises `JniError` if unsupported) or `@JniRuntime.api_available(33)`.
- Downcast views safely via `@AndroidWidget.TextView::cast(view)` or `@JniRuntime.cast(obj)`.

## Consumer Invariants & Pitfalls

- **Never block the UI thread**: Activity callbacks run on the Android main thread. Use `@JniRuntime.run_blocking` / `@JniRuntime.run_async` for blocking work and `@JniRuntime.dispatch_main` / `MainThreadMarker` to update views.
- **Local reference table exhaustion**: Long loops creating transient Java objects via `JLocal` must be wrapped in `@JniRuntime.with_local_frame(...)`.
- **Keep owners alive across raw NDK handles**: When extracting raw pointers or buffers (e.g. `DirectBuffer` / `NativeWindow`), retain the owning `JObject` via `@JniRuntime.keepalive(obj)` or scoped helpers.
- **Real-time thread GIL ban**: Never enter MoonBit callbacks or acquire the GIL on AAudio real-time threads (`@JniRuntime.is_realtime_thread()`).
- **Android link flags**: Set `MBT_TARGET=android` (or `JNI_TARGET=android`) when linking Android binaries so prebuild attaches `-llog -landroid`.
- **App packaging (`mx`)**: Use **`mx`** (`opraying/xtool`) with `mbt-app.toml` to cross-compile and package 16 KiB-aligned `.apk`, zero-Gradle `.aab`, and `android-universal` multi-ABI bundles (`mx pack -t android-arm64|android-universal`, `mx run`, `mx dev`, `mx symbolize`, `mx check`).
