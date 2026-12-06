#!/bin/sh
# Release runtime-overhead bench on the emulator with CheckJNI off.
#   android-bench.sh [iters]     (default 1000000; BENCH_ITERS also works)
# Prints "<label> <ns per op>" lines (see BUILD.md "Runtime overhead").
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"
export JNI_TARGET=android
export MOON_CC="$JNI_ROOT/scripts/android-cc/cc"
export MOON_AR="$JNI_ROOT/scripts/android-cc/ar"
DEVICE="${ANDROID_SERIAL:-emulator-5554}"
ITERS="${1:-${BENCH_ITERS:-1000000}}"
cd "$JNI_ROOT"
echo "== moon build bench =="
export ANDROID_ABI="${ANDROID_ABI:-arm64-v8a}"
case "$ANDROID_ABI" in
  arm64-v8a) BENCH_DIR="$JNI_ROOT/_build/android-arm64" ;;
  x86_64) BENCH_DIR="$JNI_ROOT/_build/android-x86_64" ;;
  armeabi-v7a) BENCH_DIR="$JNI_ROOT/_build/android-armv7" ;;
  *) echo "android-bench: unknown ABI $ANDROID_ABI" >&2; exit 1 ;;
esac
jni_android_target_dir "$BENCH_DIR"
moon build --target native --release --target-dir "$BENCH_DIR" examples/bench
ARCHIVE=$(find "$BENCH_DIR" -path '*examples/bench/bench.a' | head -n 1)
if [ -z "$ARCHIVE" ]; then
  echo "android-bench: bench.a missing" >&2
  exit 1
fi
SO="$JNI_ROOT/out/libmbt_bench.so"
mkdir -p "$JNI_ROOT/out"
"$MOON_CC" -shared -o "$SO" \
  -Wl,-z,max-page-size=16384 -Wl,-u,JNI_OnLoad -Wl,-u,jni_mbt_bench \
  -Wl,--whole-archive "$ARCHIVE" -Wl,--no-whole-archive \
  -Wl,--version-script="$SCRIPT_DIR/android-exports.map" \
  -Wl,--no-undefined -llog -landroid -lm -ldl
APK="$JNI_ROOT/out/jni-bench.apk"
"$SCRIPT_DIR/pack-apk.sh" \
  "$JNI_ROOT/examples/bench/AndroidManifest.xml" \
  "$SO" \
  libmbt_bench.so \
  "$APK" \
  "$JNI_ROOT/examples/bench/MainActivity.java"
adb -s "$DEVICE" shell setprop debug.checkjni 0
adb -s "$DEVICE" install -r "$APK" >/dev/null
adb -s "$DEVICE" logcat -c
adb -s "$DEVICE" shell am force-stop research.mbt.bench
adb -s "$DEVICE" shell am start -n research.mbt.bench/.MainActivity --ei iters "$ITERS" >/dev/null
i=0
while [ "$i" -lt 600 ]; do
  sleep 0.5
  if adb -s "$DEVICE" logcat -d -s jni-bench:I | grep -q "bench-done"; then
    break
  fi
  i=$((i + 1))
done
echo "== bench (ns per op, $(adb -s "$DEVICE" shell getprop ro.build.version.sdk | tr -d '\r') $ANDROID_ABI) =="
adb -s "$DEVICE" logcat -d -v raw -s jni-bench:I AndroidRuntime:E | grep -v '^-----'
if ! adb -s "$DEVICE" logcat -d -s jni-bench:I | grep -q "bench-done"; then
  echo "android-bench: no bench-done line" >&2
  adb -s "$DEVICE" shell setprop debug.checkjni 1
  exit 1
fi
adb -s "$DEVICE" shell setprop debug.checkjni 1