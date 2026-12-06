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
# arm64-v8a and x86_64. armeabi-v7a is attempted; MoonBit's native backend is
# LP64, so a 32-bit slice is dropped with a reason if the link fails.
ABIS="${ANDROID_ABIS:-arm64-v8a x86_64 armeabi-v7a}"
OUT="$JNI_ROOT/out"
mkdir -p "$OUT"
SYMS_DIR="$OUT/native-debug-symbols-$EXAMPLE"
rm -rf "$SYMS_DIR"
mkdir -p "$SYMS_DIR"
PACK=""
STRIP="${ANDROID_NDK_PREBUILT}/bin/llvm-strip"
for ABI in $ABIS; do
  case "$ABI" in
    arm64-v8a) DIR=android-arm64 ;;
    x86_64) DIR=android-x86_64 ;;
    armeabi-v7a) DIR=android-armv7 ;;
    *) echo "android-apk: unknown ABI $ABI" >&2; exit 1 ;;
  esac
  echo "== moon build android $EXAMPLE $ABI =="
  jni_android_target_dir "_build/$DIR"
  if ! env ANDROID_ABI="$ABI" JNI_OPT="${JNI_OPT:-1}" JNI_LTO="${JNI_LTO:-}" \
    moon build --target native --release --target-dir "_build/$DIR" "examples/$EXAMPLE"; then
    if [ "$ABI" = "armeabi-v7a" ]; then
      echo "android-apk: armeabi-v7a skipped (build failed)" >&2
      continue
    fi
    exit 1
  fi
  ARCHIVE=$(find "$JNI_ROOT/_build/$DIR" -path "*examples/$EXAMPLE/$EXAMPLE.a" | head -n 1)
  if [ -z "$ARCHIVE" ]; then
    echo "android-apk: $EXAMPLE.a not found under _build/$DIR" >&2
    exit 1
  fi
  SO="$OUT/libmbt_${EXAMPLE}.${ABI}.so"
  env ANDROID_ABI="$ABI" JNI_OPT="${JNI_OPT:-1}" JNI_LTO="${JNI_LTO:-}" \
    "$MOON_CC" -shared -o "$SO" \
    -Wl,--whole-archive "$ARCHIVE" -Wl,--no-whole-archive \
    -Wl,--wrap=moonbit_panic -Wl,--version-script="$SCRIPT_DIR/android-exports.map" \
    -Wl,--no-undefined -llog -landroid -lm -ldl
  BEFORE=$(wc -c < "$SO" | tr -d ' ')
  mkdir -p "$SYMS_DIR/$ABI"
  cp "$SO" "$SYMS_DIR/$ABI/libmbt_${EXAMPLE}.so"
  if [ "${JNI_STRIP:-1}" = "1" ] && [ -x "$STRIP" ]; then
    "$STRIP" --strip-unneeded "$SO"
  fi
  AFTER=$(wc -c < "$SO" | tr -d ' ')
  echo "so $ABI unstripped=$BEFORE stripped=$AFTER $SO"
  PACK="$PACK $ABI:$SO"
  if [ "$ABI" = "arm64-v8a" ]; then
    cp "$SO" "$OUT/libmbt_$EXAMPLE.so"
  fi
done
if [ -z "$PACK" ]; then
  echo "android-apk: no ABI produced" >&2
  exit 1
fi

# An example with its own Java entry (bench) ships it; the others use the
# generated mbt.runtime.MbtActivity.
# shellcheck disable=SC2046
JNI_PACK_LIBS="$PACK" "$SCRIPT_DIR/pack-apk.sh" \
  "$JNI_ROOT/examples/$EXAMPLE/AndroidManifest.xml" \
  "$OUT/libmbt_$EXAMPLE.so" \
  "libmbt_$EXAMPLE.so" \
  "$OUT/jni-$EXAMPLE.apk" \
  $(find "$JNI_ROOT/examples/$EXAMPLE" -maxdepth 1 -name '*.java' | sort)
echo "apk bytes: $(wc -c < "$OUT/jni-$EXAMPLE.apk" | tr -d ' ')"
SYM_ZIP="$OUT/jni-$EXAMPLE-native-symbols.zip"
rm -f "$SYM_ZIP"
(cd "$SYMS_DIR" && zip -q -r "$SYM_ZIP" .)
echo "symbols zip: $SYM_ZIP ($(wc -c < "$SYM_ZIP" | tr -d ' ') bytes)"
