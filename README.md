# opraying/jni

Android for MoonBit. Generated packages cover the Android SDK. A hand-written runtime supplies JNI references, a scoped lock, and errors. An application does not ship Kotlin or Java source. The UI is Android views created from MoonBit.

## Scripts

`./scripts/jni-build.sh` is the entry point: `generate`, `check`, and `test`. `./scripts/ci.sh` is the full gate. `./scripts/new-app.sh` scaffolds an application. Commands and invariants are in `AGENTS.md`.

## Design

Bindings are generated from `android.jar`. The compile SDK and the minimum SDK are the floors in `JniTools/translation-config.toml` and `scripts/env.sh`. APIs newer than the minimum are guarded and fail with `JniError` on older devices. Local JNI references are released at the end of a frame so a long list does not overflow the local table.

## Example

`examples/hello` builds a list row. A recycled view is reused. A new row is a `TextView`:

```moonbit
fn row_view(
  index : Int32,
  convert : @AndroidView.View?,
  parent : @AndroidView.ViewGroup,
) -> @AndroidView.View? {
  let ctx = parent.context()
  let view = match convert {
    Some(old) =>
      match @AndroidWidget.TextView::cast(old) {
        Some(text) => text
        None => @AndroidWidget.TextView::new(ctx)
      }
    None => @AndroidWidget.TextView::new(ctx)
  }
  view.set_text(index.to_string())
  Some(view.as_view())
}
```

`./scripts/new-app.sh` creates an application directory. `examples/counter` and `examples/notes` are complete activities. Device tests run with `jni-build.sh device-test`.

## Layers

`JniRuntime` is the runtime: the environment, local frames, and errors. Generated packages are the SDK classes. Typed helpers accept MoonBit strings and raise `JniError` instead of returning a bare status code.

## Hand-written sources

Most top-level Android/Java/AndroidX directories are generated bindings linked from the [`generated/`](generated/) submodule (`opraying/mbt-generated`, branch `jni`). Focus edits on the hand-written core and generator:

- [JniEncode/](JniEncode/) — JVM type and method descriptor encoding.
- [JniRuntime/](JniRuntime/) — JNI environment, local/global reference frames, exceptions, and native audio/OS helpers.
- [JniTools/](JniTools/), [JniGen/](JniGen/), and [JniHostGen/](JniHostGen/) — bytecode/SDK parser and MoonBit binding generator (`JniTools/TRANSLATOR.md`).
- [JniUi/](JniUi/) and [JniHarness/](JniHarness/) — declarative view mount helpers and device-test harness.
- Primary typed overlays (non-`*.generated.mbt` files): [AndroidView/](AndroidView/), [AndroidGraphics/](AndroidGraphics/), [JavaNet/](JavaNet/).
- [scripts/](scripts/) — build/APK/CI entry points ([`jni-build.sh`](scripts/jni-build.sh), [`env.sh`](scripts/env.sh), [`prebuild.mbtx`](scripts/prebuild.mbtx)).

## License

Apache-2.0. Copyright the opraying contributors.
