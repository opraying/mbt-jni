# jni

MoonBit bindings to JNI, for Android apps written in MoonBit.

The activity class is generated, so the app does not need Kotlin. Each Java or Android package links to its page in the [Android reference](https://developer.android.com/reference). JniUi is the hand-written UI tree: change one string without rebuilding the screen.

The runtime, the generated packages, and JniUi run on the emulator. The first set of packages is tested. The rest have a smoke test. Multi-ABI builds, and keeping UI state after the process is killed, are still in progress.

## Examples

- [counter](examples/counter) — a button that adds one.
- [hello](examples/hello) — a long list.
- [notes](examples/notes) — notes that can be shared and survive a force-stop.
