#!/bin/sh
# Write examples/<name>: a JniUi counter that android-apk.sh can pack.
#   ./scripts/new-app.sh counter
set -eu

if [ "$#" -ne 1 ]; then
  echo "usage: new-app.sh <name>" >&2
  exit 1
fi
NAME=$1
case "$NAME" in
  *[!a-z0-9_]*)
    echo "new-app: name must be [a-z0-9_]+" >&2
    exit 1
    ;;
esac

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
DEST="$ROOT/examples/$NAME"
if [ -e "$DEST" ]; then
  echo "new-app: $DEST already exists" >&2
  exit 1
fi
mkdir -p "$DEST"

cat > "$DEST/AndroidManifest.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="research.mbt.$NAME">
    <uses-sdk android:minSdkVersion="33" android:targetSdkVersion="35" />
    <application android:label="mbt $NAME" android:hasCode="true">
        <activity android:name="mbt.runtime.MbtActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOF

cat > "$DEST/moon.pkg" <<EOF
import {
  "opraying/jni/JniRuntime",
  "opraying/jni/JniUi",
  "opraying/jni/AndroidApp",
  "moonbitlang/core/ref",
}

pkgtype(kind: "foreign_library")
supported_targets = "native"

options(
  "native-stub": [ "entry.c" ],
)
EOF

cat > "$DEST/entry.c" <<EOF
/* $NAME has no handwritten JNI entry. MbtActivity.onCreate reaches MoonBit. */
EOF

cat > "$DEST/ui.mbt" <<EOF
///|
let count : @ref.Ref[Int] = @ref.Ref(0)

///|
let mounted : @ref.Ref[@JniUi.Mount?] = @ref.Ref(None)

///|
fn screen() -> @JniUi.Node {
  @JniUi.column(
    "root",
    [
      @JniUi.text(count.val.to_string(), key="value"),
      @JniUi.button("+", add_one, key="plus"),
    ],
  )
}

///|
fn add_one() -> Unit {
  count.val = count.val + 1
  match mounted.val {
    Some(ui) => ui.rerender(screen())
    None => ()
  }
}

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("$NAME")
  mounted.val = Some(@JniUi.mount(activity, screen()))
}

///|
fn destroy(_activity : @AndroidApp.Activity) -> Unit {
  match mounted.val {
    Some(ui) => ui.unmount()
    None => ()
  }
  mounted.val = None
}

///|
fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build, on_destroy=destroy))
}
EOF

echo "new-app: wrote $DEST"
