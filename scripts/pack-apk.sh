#!/bin/sh
# Dex + pack one already-built .so. No Kotlin.
# Usage: pack-apk.sh MANIFEST SO_FILE LIB_BASENAME OUT_APK [extra.java ...]
set -eu

if [ "$#" -lt 4 ]; then
  echo "usage: pack-apk.sh MANIFEST SO_FILE LIB_BASENAME OUT_APK [extra.java ...]" >&2
  exit 1
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

MANIFEST=$1
SO_FILE=$2
LIB_BASE=$3
OUT_APK=$4
shift 4

if [ ! -f "$ANDROID_JAR" ]; then
  echo "pack-apk: android.jar not found at $ANDROID_JAR" >&2
  exit 1
fi
if [ ! -x "$ANDROID_BUILD_TOOLS/d8" ]; then
  echo "pack-apk: d8 not found at $ANDROID_BUILD_TOOLS" >&2
  exit 1
fi

HOST_DIR="$JNI_ROOT/out/host-classes"
mkdir -p "$HOST_DIR"
LIB_NAME=$(basename "$LIB_BASE" .so)
LIB_NAME=${LIB_NAME#lib}
# Host tools must not inherit the Android cross compiler.
(
  cd "$JNI_ROOT"
  env -u MOON_CC -u MOON_AR -u JNI_TARGET \
    JNI_HOST_DIR="$HOST_DIR" JNI_LIB_NAME="$LIB_NAME" \
    moon run --target native JniHostGen
)

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jni-apk.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/classes"

RUNTIME_JAVA="$JNI_ROOT/JniRuntime/java/mbt/runtime/MbtHandler.java"
# shellcheck disable=SC2086
"$JAVA_HOME/bin/javac" --release 17 -classpath "$ANDROID_JAR" \
  -d "$WORK/classes" "$RUNTIME_JAVA" "$@"
cp "$HOST_DIR"/*.class "$WORK/classes/"

# shellcheck disable=SC2046
"$ANDROID_BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api 26 \
  --output "$WORK" $(find "$WORK/classes" -name '*.class')

"$ANDROID_BUILD_TOOLS/aapt2" link -o "$WORK/unsigned.apk" \
  --manifest "$MANIFEST" \
  -I "$ANDROID_JAR" \
  --min-sdk-version 26 --target-sdk-version "$ANDROID_API"
(
  cd "$WORK"
  zip -q -j unsigned.apk classes.dex
  if [ -n "${JNI_PACK_LIBS:-}" ]; then
    for item in $JNI_PACK_LIBS; do
      abi=${item%%:*}
      so=${item#*:}
      mkdir -p "lib/$abi"
      cp "$so" "lib/$abi/$LIB_BASE"
      zip -q -0 unsigned.apk "lib/$abi/$LIB_BASE"
    done
  else
    mkdir -p "lib/arm64-v8a"
    cp "$SO_FILE" "lib/arm64-v8a/$LIB_BASE"
    zip -q -0 unsigned.apk "lib/arm64-v8a/$LIB_BASE"
  fi
)
"$ANDROID_BUILD_TOOLS/zipalign" -f -P 16 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
KS="$JNI_ROOT/debug.keystore"
if [ ! -f "$KS" ]; then
  "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$KS" -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=jni"
fi
mkdir -p "$(dirname "$OUT_APK")"
"$ANDROID_BUILD_TOOLS/apksigner" sign --ks "$KS" --ks-pass pass:android \
  --key-pass pass:android --out "$OUT_APK" "$WORK/aligned.apk"
echo "apk: $OUT_APK"
