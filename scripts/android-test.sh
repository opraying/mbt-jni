#!/bin/sh
# Run MoonBit *_device_test.mbt files inside an app process on the emulator.
#   android-test.sh [-p package] [--abi ABI] [--androidx] [--repeat N] [--build-only] [file.mbt ...]
# --androidx (automatic for Androidx* / ComGoogleAndroidMaterial* packages)
# packs the androidx artifacts from JNI_ANDROIDX_DIRS into the APK.
# Default package is opraying/jni/JniRuntime. With no files, every *_device_test.mbt
# in that package is run, each as its own native entry. Zero tests is a failure.
# CheckJNI must be on (debuggable APK + debug.checkjni). --repeat N runs the
# files N times (a fresh process each time) after one build and install.
# --build-only stops after linking out/abi/libmbt_device.<abi>.so with
# -Wl,--no-undefined (no device needed; scripts/check-abi.sh uses it).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

export JNI_TARGET=android
export JNI_ABORT_ON_RT_GIL=1
export MOON_CC="$JNI_ROOT/scripts/android-cc/cc"
export MOON_AR="$JNI_ROOT/scripts/android-cc/ar"
DEVICE="${ANDROID_SERIAL:-emulator-5554}"
ABI="${ANDROID_ABI:-arm64-v8a}"
PKG="opraying/jni/JniRuntime"
FILES=""
RELEASE=1
ANDROIDX=""
REPEAT=1
BUILD_ONLY=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --androidx)
      ANDROIDX=1
      shift
      ;;
    -p)
      PKG="$2"
      shift 2
      ;;
    --abi)
      ABI="$2"
      shift 2
      ;;
    --debug)
      RELEASE=0
      shift
      ;;
    --repeat)
      REPEAT="$2"
      shift 2
      ;;
    --build-only)
      BUILD_ONLY=1
      shift
      ;;
    *)
      FILES="$FILES $1"
      shift
      ;;
  esac
done

case "$ABI" in
  arm64-v8a) TARGET_DIR="$JNI_ROOT/_build/android-arm64" ;;
  x86_64) TARGET_DIR="$JNI_ROOT/_build/android-x86_64" ;;
  armeabi-v7a) TARGET_DIR="$JNI_ROOT/_build/android-armv7" ;;
  *) echo "android-test: unknown ABI $ABI" >&2; exit 1 ;;
esac
export ANDROID_ABI="$ABI"
jni_android_target_dir "$TARGET_DIR"

if [ "$RELEASE" -eq 1 ]; then
  MOON_REL="--release"
  unset JNI_COUNT
else
  MOON_REL=""
  # moon does not pass this to dependency C files. The cc wrapper adds it,
  # and the object has to be rebuilt because the compiler command did not change.
  export JNI_COUNT=1
  rm -f "$TARGET_DIR/native/debug/test/JniRuntime/runtime.o"
fi

REL="${PKG#opraying/jni/}"
REL="${REL#jni/}"
PKG_DIR="$JNI_ROOT/$REL"
if [ ! -d "$PKG_DIR" ]; then
  echo "android-test: no directory for $PKG" >&2
  exit 1
fi
if [ -z "$FILES" ]; then
  FILES=$(find "$PKG_DIR" -maxdepth 1 -name '*_device_test.mbt' -exec basename {} \; | sort)
fi
if [ -z "$FILES" ]; then
  echo "android-test: no device tests" >&2
  exit 1
fi

if [ "$BUILD_ONLY" -eq 0 ] && ! adb -s "$DEVICE" get-state >/dev/null 2>&1; then
  echo "android-test: $DEVICE is not online." >&2
  echo "android-test: start a google_apis AVD with snapshot load (notes/14). LabPlay35 is Play-only." >&2
  exit 1
fi

cd "$JNI_ROOT"
mkdir -p "$TARGET_DIR"
echo "== moon test $MOON_REL --build-only $PKG =="
moon test $MOON_REL --build-only -p "$PKG" --target native --target-dir "$TARGET_DIR"

DRIVER=$(find "$TARGET_DIR" -name '__generated_driver_for_blackbox_test.mbt' -path "*${REL}*" | head -n 1)
EXE=$(find "$TARGET_DIR" -name "$(basename "$REL").blackbox_test.exe" | head -n 1)
if [ -z "$DRIVER" ] || [ -z "$EXE" ]; then
  echo "android-test: blackbox driver or exe missing for $PKG" >&2
  exit 1
fi

ENTRY_O="$TARGET_DIR/android-test-entry.o"
"$MOON_CC" -c "$JNI_ROOT/scripts/android-test-entry.c" \
  -I "$JNI_ROOT/JniRuntime" -I "$MOON_TOOLCHAIN_ROOT/include" \
  -o "$ENTRY_O"

LINK_LINE=$(moon test $MOON_REL --build-only --dry-run -p "$PKG" --target native --target-dir "$TARGET_DIR" 2>&1 | grep "$(basename "$REL").blackbox_test.exe" | head -n 1)
if [ -z "$LINK_LINE" ]; then
  echo "android-test: dry-run did not print the blackbox link line" >&2
  exit 1
fi

SO="$JNI_ROOT/out/libmbt_device.so"
STRICT=""
if [ "$BUILD_ONLY" -eq 1 ]; then
  SO="$JNI_ROOT/out/abi/libmbt_device.$ABI.so"
  # Every symbol must resolve against the NDK libraries at link time.
  STRICT="-Wl,--no-undefined"
fi
mkdir -p "$(dirname "$SO")"
python3 - "$LINK_LINE" "$SO" "$ENTRY_O" "$MOON_CC" "$STRICT" <<'PY'
import shlex, subprocess, sys
parts = shlex.split(sys.argv[1])
if parts and (parts[0].endswith("/cc") or parts[0].endswith("clang")):
    parts = parts[1:]
out = []
skip = False
for p in parts:
    if skip:
        skip = False
        continue
    if p == "-o":
        skip = True
        continue
    out.append(p)
cmd = [sys.argv[4], "-shared", "-o", sys.argv[2],
       "-Wl,-z,max-page-size=16384", "-Wl,-u,JNI_OnLoad",
       "-Wl,--wrap=moonbit_panic", "-Wl,--export-dynamic", "-ldl",
       sys.argv[3]] + out
if sys.argv[5]:
    cmd += [sys.argv[5], "-llog", "-landroid", "-lm", "-ldl"]
raise SystemExit(subprocess.call(cmd))
PY

if ! "$ANDROID_NDK_PREBUILT/bin/llvm-nm" -D "$SO" | grep -q ' JNI_OnLoad$'; then
  echo "android-test: JNI_OnLoad is not exported from $SO" >&2
  exit 1
fi
if [ "$BUILD_ONLY" -eq 1 ]; then
  echo "android-test: built $SO"
  exit 0
fi

# androidx / Material packages need the libraries' classes and resources in
# the APK, and the manifest names the AppCompat host (a generated MoonBit
# subclass, mbt.sub.androidx.appcompat.app.AppCompatActivity).
if [ -z "$ANDROIDX" ]; then
  case "$REL" in
    Androidx*|ComGoogleAndroidMaterial*) ANDROIDX=1 ;;
    *) ANDROIDX=0 ;;
  esac
fi
APK="$JNI_ROOT/out/jni-device-test.apk"
if [ "$ANDROIDX" = 1 ]; then
  JNI_PACK_ANDROIDX=1 "$SCRIPT_DIR/pack-apk.sh" \
    "$JNI_ROOT/examples/device-test/androidx/AndroidManifest.xml" \
    "$SO" \
    libmbt_device.so \
    "$APK" \
    "$JNI_ROOT/examples/device-test/MainActivity.java"
else
  "$SCRIPT_DIR/pack-apk.sh" \
    "$JNI_ROOT/examples/device-test/AndroidManifest.xml" \
    "$SO" \
    libmbt_device.so \
    "$APK" \
    "$JNI_ROOT/examples/device-test/MainActivity.java"
fi

adb -s "$DEVICE" shell setprop debug.checkjni 1
adb -s "$DEVICE" shell setprop debug.jni.abort_on_rt_gil 1
adb -s "$DEVICE" install -r -t "$APK" >/dev/null

SUMMARY=$(mktemp)
: > "$SUMMARY"
FAIL=0
RAN=0
ROUND=1
while [ "$ROUND" -le "$REPEAT" ]; do
if [ "$REPEAT" -gt 1 ]; then
  echo "== round $ROUND/$REPEAT =="
fi
for file in $FILES; do
  file=$(basename "$file")
  SPEC=$(python3 - "$DRIVER" "$file" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
name = sys.argv[2]
m = re.search(r'"' + re.escape(name) + r'"\s*:\s*\{', text)
if not m:
    sys.exit("not in driver: " + name)
body = text[m.end():]
body = body.split("}", 1)[0]
idxs = [int(n) for n in re.findall(r"(\d+)\s*:", body)]
if not idxs:
    sys.exit("no tests in " + name)
print("%s:0-%d" % (name, max(idxs) + 1))
PY
)
  echo "== $SPEC =="
  # Stop the previous process before clearing: a late line from it (its
  # main-looper activity-exit) must not land in this run's log.
  adb -s "$DEVICE" shell am force-stop research.mbt.testharness
  adb -s "$DEVICE" logcat -c
  adb -s "$DEVICE" shell am start -n research.mbt.testharness/.MainActivity \
    --es spec "$SPEC" >/dev/null
  LOG=$(mktemp)
  i=0
  while [ "$i" -lt 90 ]; do
    sleep 0.5
    adb -s "$DEVICE" logcat -d -s jni-test:I AndroidRuntime:E libc:F DEBUG:F > "$LOG" || true
    # test-exit is logged by the test thread right after the tests return.
    # activity-exit comes later through the main looper, which a slow frame
    # can hold up, so it is not a completion signal.
    if grep -q "test-exit=" "$LOG"; then
      break
    fi
    if grep -q "Fatal signal\|FATAL EXCEPTION" "$LOG"; then
      break
    fi
    i=$((i + 1))
  done
  cat "$LOG"
  PARSE=0
  python3 - "$LOG" "$DRIVER" "$file" "$SUMMARY" <<'PY' || PARSE=$?
import json, re, sys
log, driver, filename, summary = sys.argv[1:]
text = open(log, encoding="utf-8", errors="replace").read()
names = {}
src = open(driver, encoding="utf-8").read()
m = re.search(r'"' + re.escape(filename) + r'"\s*:\s*\{', src)
body = src[m.end():].split("}", 1)[0] if m else ""
for idx, raw in re.findall(r'(\d+)\s*:\s*\([^,]+,\s*\["((?:\\.|[^"\\])*)"\]\)', body):
    names[int(idx)] = bytes(raw, "utf-8").decode("unicode_escape")
results = re.findall(
    r'\{"type":"result","file":"((?:\\.|[^"\\])*)","index":(\d+),"message":"((?:\\.|[^"\\])*)"\}',
    text,
)
exit_m = re.search(r"test-exit=(-?\d+)", text) or re.search(r"activity-exit=(-?\d+)", text)
code = int(exit_m.group(1)) if exit_m else 1
crashed = "Fatal signal" in text or "FATAL EXCEPTION" in text
lines = []
if not results or crashed or code != 0:
    if not results:
        lines.append("FAIL %s (no result, exit=%s)" % (filename, code))
    for fname, idx, msg in results:
        label = names.get(int(idx), "%s#%s" % (fname, idx))
        why = msg if msg else ("exit %s" % code)
        lines.append("FAIL %s (%s)" % (label, why))
    if crashed and not lines:
        lines.append("FAIL %s (process crashed)" % filename)
else:
    for fname, idx, msg in results:
        label = names.get(int(idx), "%s#%s" % (fname, idx))
        if msg:
            lines.append("FAIL %s (%s)" % (label, msg))
        else:
            lines.append("PASS %s" % label)
with open(summary, "a", encoding="utf-8") as out:
    for line in lines:
        out.write(line + "\n")
raise SystemExit(3 if any(l.startswith("FAIL") for l in lines) else 0)
PY
  if [ "$PARSE" -ne 0 ]; then
    # Keep the whole device log of a failing file for diagnosis.
    mkdir -p "$JNI_ROOT/out/device-test-logs"
    adb -s "$DEVICE" logcat -d > "$JNI_ROOT/out/device-test-logs/$file.log" 2>/dev/null || true
    echo "android-test: full log in out/device-test-logs/$file.log"
  fi
  rm -f "$LOG"
done
ROUND=$((ROUND + 1))
done

echo "== checkjni =="
CHECK_LOG=$(adb -s "$DEVICE" logcat -d)
printf '%s\n' "$CHECK_LOG" | grep -E -i -e 'CheckJNI|Xcheck:jni' | head -n 5 || true
if ! printf '%s\n' "$CHECK_LOG" | grep -E -q -i -e 'CheckJNI|Xcheck:jni'; then
  echo "android-test: CheckJNI is not on (debuggable APK + debug.checkjni)" >&2
  exit 1
fi

echo "== results =="
cat "$SUMMARY"
RAN=$(grep -c '^PASS \|^FAIL ' "$SUMMARY" || true)
BAD=$(grep -c '^FAIL ' "$SUMMARY" || true)
echo "$RAN ran, $BAD failed"
if [ "$RAN" -eq 0 ] || [ "$BAD" -ne 0 ]; then
  exit 1
fi