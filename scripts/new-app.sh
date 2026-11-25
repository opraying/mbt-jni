#!/bin/sh
# Write examples/<name>: an AndroidWidget counter that android-apk.sh can pack.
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
    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="35" />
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
  "opraying/jni/AndroidApp",
  "opraying/jni/AndroidWidget",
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
let click_sub : @ref.Ref[@JniRuntime.Subscription?] = @ref.Ref(None)

///|
fn build(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("$NAME")
  let layout = @AndroidWidget.LinearLayout::new(activity)
  layout.set_orientation(1)
  let label = @AndroidWidget.TextView::new(activity)
  label.set_text("0")
  let button = @AndroidWidget.Button::new(activity)
  button.set_text("+")
  click_sub.val = Some(
    button.on_click(fn(_v) {
      count.val = count.val + 1
      label.set_text(count.val.to_string())
    }),
  )
  let row_params = @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2)
  layout.add_view_layout_params(label, row_params)
  layout.add_view_layout_params(button, row_params)
  activity.set_content_view(layout)
}

///|
fn destroy(_activity : @AndroidApp.Activity) -> Unit {
  match click_sub.val {
    Some(sub) => sub.cancel()
    None => ()
  }
  click_sub.val = None
}

///|
fn init {
  @AndroidApp.run_app(on_create=build, on_destroy=destroy)
}
EOF

echo "wrote $DEST (run ./scripts/jni-build.sh apk $NAME)"
