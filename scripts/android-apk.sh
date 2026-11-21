#!/bin/sh
# moon builds the Android objects. This script only links the foreign-library
# archive into a .so (moon archives, it does not emit a shared library) and packs.
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

export JNI_TARGET=android
export MOON_CC="$JNI_ROOT/scripts/android-cc/cc"
export MOON_AR="$JNI_ROOT/scripts/android-cc/ar"

EXAMPLE=${1:-hello}
cd "$JNI_ROOT"
echo "== moon build android $EXAMPLE =="
moon build --target native --release --target-dir _build/android-arm64 "examples/$EXAMPLE"

ARCHIVE=$(find "$JNI_ROOT/_build/android-arm64" -path "*examples/$EXAMPLE/$EXAMPLE.a" | head -n 1)
if [ -z "$ARCHIVE" ]; then
  echo "android-apk: $EXAMPLE.a not found under _build/android-arm64" >&2
  exit 1
fi
echo "archive: $ARCHIVE"

OUT="$JNI_ROOT/out"
mkdir -p "$OUT"
SO="$OUT/libmbt_$EXAMPLE.so"
"$MOON_CC" -shared -o "$SO" \
  -Wl,--whole-archive "$ARCHIVE" -Wl,--no-whole-archive \
  -llog -lm

"$SCRIPT_DIR/pack-apk.sh" \
  "$JNI_ROOT/examples/$EXAMPLE/AndroidManifest.xml" \
  "$SO" \
  "libmbt_$EXAMPLE.so" \
  "$OUT/jni-$EXAMPLE.apk"
