#!/usr/bin/env bash
# End-to-end smoke of the example apps on every attached emulator/device.
#   apk-smoke.sh [-s SERIAL]... [--no-build] [--timeout SECS] [example ...]
# Builds each example with android-apk.sh (all ANDROID_ABIS), installs it,
# launches it with CheckJNI on (debug.checkjni=1) and drives a short scenario
# through uiautomator/input. A run fails on a crash, an ANR, a JNI error
# (CheckJNI "JNI DETECTED ERROR", UnsatisfiedLinkError, a jni-mbt abort) in the
# app's processes, or a scenario check that does not hold. "abort" is the
# negative case: it must die through the jni-mbt panic hook (SIGABRT) and
# nothing else. Every adb call is bounded by a timeout.
# Default serials: every adb device in state "device". Default examples:
# hello counter notes abort bench.
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"
cd "$JNI_ROOT"

SERIALS=()
EXAMPLES=()
BUILD=1
STEP_TIMEOUT=40
while [[ $# -gt 0 ]]; do
  case "$1" in
    -s|--serial) SERIALS+=("$2"); shift 2 ;;
    --no-build) BUILD=0; shift ;;
    --timeout) STEP_TIMEOUT="$2"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    -*) echo "apk-smoke: unknown flag $1" >&2; exit 1 ;;
    *) EXAMPLES+=("$1"); shift ;;
  esac
done
[[ ${#EXAMPLES[@]} -gt 0 ]] || EXAMPLES=(hello counter notes abort bench)

# timeout(1) is not part of macOS; perl's alarm is.
tmo() {
  local secs=$1
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
  else
    perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$secs" "$@"
  fi
}

if [[ ${#SERIALS[@]} -eq 0 ]]; then
  while read -r serial state; do
    [[ "$state" == device ]] && SERIALS+=("$serial")
  done < <(tmo 10 adb devices | tail -n +2)
fi
if [[ ${#SERIALS[@]} -eq 0 ]]; then
  echo "apk-smoke: no device online" >&2
  exit 1
fi

OUT_DIR="$JNI_ROOT/out/apk-smoke"
mkdir -p "$OUT_DIR"
SUMMARY="$OUT_DIR/summary.txt"
: > "$SUMMARY"

pkg_of() {
  sed -n 's/.*package="\([^"]*\)".*/\1/p' "examples/$1/AndroidManifest.xml" | head -n 1
}

# uiautomator dump of the current screen -> $OUT_DIR/ui.xml
ui_dump() {
  local dev=$1
  tmo 20 adb -s "$dev" shell uiautomator dump /sdcard/mbt-smoke.xml >/dev/null 2>&1 || return 1
  tmo 10 adb -s "$dev" shell cat /sdcard/mbt-smoke.xml > "$OUT_DIR/ui.xml" 2>/dev/null
}

# ui_query text|class WANT: center "x y" of the first node whose text (or
# class) is WANT, from the last dump.
ui_query() {
  python3 - "$OUT_DIR/ui.xml" "$1" "$2" <<'PY'
import re, sys, xml.etree.ElementTree as ET
path, mode, want = sys.argv[1:]
try:
    root = ET.parse(path).getroot()
except Exception:
    sys.exit(2)
for node in root.iter("node"):
    if (mode == "text" and node.get("text") == want) or (mode == "class" and node.get("class") == want):
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
        if m:
            x1, y1, x2, y2 = map(int, m.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2)
        sys.exit(0)
sys.exit(1)
PY
}

# Retry the dump until WANT shows up (the first frame may still be the splash).
wait_ui() {
  local dev=$1 want=$2 mode=${3:-text} i=0
  while [[ $i -lt 10 ]]; do
    if ui_dump "$dev" && ui_query "$mode" "$want" >/dev/null; then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

tap_ui() {
  local dev=$1 want=$2 mode=${3:-text} xy
  ui_dump "$dev" || return 1
  xy=$(ui_query "$mode" "$want") || return 1
  # shellcheck disable=SC2086
  tmo 10 adb -s "$dev" shell input tap $xy
}

# Scenarios print why they failed and return non-zero.
scenario_hello() {
  local dev=$1
  wait_ui "$dev" "written in moonbit" || { echo "title missing"; return 1; }
  ui_query text 0 >/dev/null || { echo "adapter row 0 missing"; return 1; }
  # Fling the 10000-row ListView: getView/getItem callbacks into MoonBit.
  tmo 10 adb -s "$dev" shell input swipe 500 1800 500 400 120
  tmo 10 adb -s "$dev" shell input swipe 500 1800 500 400 120
  sleep 1
  ui_dump "$dev" || { echo "dump failed"; return 1; }
  if ui_query text 0 >/dev/null; then
    echo "list did not scroll"
    return 1
  fi
}

scenario_counter() {
  local dev=$1 n
  wait_ui "$dev" "+" || { echo "+ button missing"; return 1; }
  for n in 1 2 3; do
    tap_ui "$dev" "+" || { echo "tap $n failed"; return 1; }
    sleep 0.5
  done
  wait_ui "$dev" "3" || { echo "counter is not 3 after three taps"; return 1; }
}

scenario_notes() {
  local dev=$1 i=0
  wait_ui "$dev" "add" || { echo "add button missing"; return 1; }
  tap_ui "$dev" android.widget.EditText class || { echo "no EditText"; return 1; }
  sleep 0.5
  tmo 10 adb -s "$dev" shell input text smokenote
  sleep 0.5
  tap_ui "$dev" "add" || { echo "tap add failed"; return 1; }
  # The list row reads smokenote and the draft is cleared.
  while [[ $i -lt 10 ]]; do
    ui_dump "$dev" || true
    if python3 - "$OUT_DIR/ui.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
nodes = list(root.iter("node"))
edit = [n for n in nodes if n.get("class") == "android.widget.EditText"]
rows = [n for n in nodes if n.get("class") == "android.widget.TextView" and n.get("text") == "smokenote"]
sys.exit(0 if rows and edit and edit[0].get("text") != "smokenote" else 1)
PY
    then
      return 0
    fi
    sleep 1
    i=$((i + 1))
  done
  echo "note row missing or draft not cleared"
  return 1
}

scenario_bench() {
  local dev=$1 i=0
  while [[ $i -lt $((STEP_TIMEOUT * 2)) ]]; do
    if tmo 10 adb -s "$dev" logcat -d -s jni-bench:I | grep -q "bench-done"; then
      return 0
    fi
    sleep 0.5
    i=$((i + 1))
  done
  echo "no bench-done line"
  return 1
}

# abort: the panic must surface as the jni-mbt abort line and SIGABRT.
# libc logs the process name cut to its last 15 characters.
scenario_abort() {
  local dev=$1 pkg=$2 i=0 log
  pkg=${pkg: -15}
  while [[ $i -lt $((STEP_TIMEOUT * 2)) ]]; do
    if tmo 10 adb -s "$dev" logcat -d -v threadtime | grep -q "Fatal signal 6.*($pkg)"; then
      break
    fi
    sleep 0.5
    i=$((i + 1))
  done
  log=$(tmo 10 adb -s "$dev" logcat -d -v threadtime)
  grep -E -q "jni-mbt *: abort: moonbit panic" <<<"$log" || { echo "no jni-mbt panic line"; return 1; }
  grep -q "Fatal signal 6.*($pkg)" <<<"$log" || { echo "no SIGABRT"; return 1; }
}

# A system ANR dialog (common on a just-booted emulator: "System UI isn't
# responding") sits on top of the app and hides its views from uiautomator.
# Close it before launching; an ANR of the app itself is still a failure.
clear_system_dialogs() {
  local dev=$1 focus i
  for i in 1 2 3; do
    focus=$(tmo 10 adb -s "$dev" shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus || true)
    grep -q "Not Responding" <<<"$focus" || return 0
    echo "apk-smoke: closing system dialog on $dev: ${focus##*u0 }"
    tmo 10 adb -s "$dev" shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
    tmo 10 adb -s "$dev" shell input keyevent KEYCODE_BACK || true
    sleep 2
  done
}

run_one() {
  local dev=$1 ex=$2 pkg comp api log pids why="" status=0
  pkg=$(pkg_of "$ex")
  api=$(tmo 10 adb -s "$dev" shell getprop ro.build.version.sdk | tr -d '\r')
  echo "== $ex on $dev (API $api) =="
  tmo 10 adb -s "$dev" shell setprop debug.checkjni 1
  tmo 10 adb -s "$dev" shell setprop debug.jni.abort_on_rt_gil 1
  tmo 10 adb -s "$dev" shell am force-stop "$pkg" || true
  if ! tmo 120 adb -s "$dev" install -r -t "out/jni-$ex.apk" >/dev/null; then
    echo "FAIL $ex $dev api=$api (install)" | tee -a "$SUMMARY"
    return 1
  fi
  clear_system_dialogs "$dev"
  tmo 10 adb -s "$dev" logcat -c
  comp=$(tmo 10 adb -s "$dev" shell cmd package resolve-activity --brief "$pkg" | tr -d '\r' | tail -n 1)
  local start_args=()
  # bench: a short run (the full one is scripts/android-bench.sh).
  [[ "$ex" == bench ]] && start_args=(--ei iters 20000)
  local t0=$SECONDS
  tmo "$STEP_TIMEOUT" adb -s "$dev" shell am start -W -n "$comp" "${start_args[@]}" >/dev/null || true
  case "$ex" in
    hello) why=$(scenario_hello "$dev") || status=1 ;;
    counter) why=$(scenario_counter "$dev") || status=1 ;;
    notes) why=$(scenario_notes "$dev") || status=1 ;;
    abort) why=$(scenario_abort "$dev" "$pkg") || status=1 ;;
    bench) why=$(scenario_bench "$dev") || status=1 ;;
    *) sleep 3 ;;
  esac
  log="$OUT_DIR/$ex.$dev.log"
  tmo 20 adb -s "$dev" logcat -d -v threadtime > "$log" || true
  # Lines of the app's processes (pid column) plus lines naming the package.
  pids=$(sed -n "s/.*Start proc \([0-9][0-9]*\):$pkg.*/\1/p" "$log" | sort -u | tr '\n' ' ')
  local app_log="$OUT_DIR/$ex.$dev.app.log"
  # shellcheck disable=SC2086
  python3 - "$log" "$pkg" $pids > "$app_log" <<'PY'
import sys
path, pkg, *pids = sys.argv[1:]
for line in open(path, encoding="utf-8", errors="replace"):
    cols = line.split()
    if (len(cols) > 3 and cols[2] in pids) or pkg in line:
        sys.stdout.write(line)
PY
  if ! grep -q "Xcheck:jni" "$app_log"; then
    why="${why:+$why; }CheckJNI not enabled"
    status=1
  fi
  local bad="FATAL EXCEPTION|JNI DETECTED ERROR|UnsatisfiedLinkError|ANR in $pkg|Fatal signal|jni-mbt *: abort"
  [[ "$ex" == abort ]] && bad="FATAL EXCEPTION|JNI DETECTED ERROR|UnsatisfiedLinkError|ANR in $pkg"
  if grep -E -q "$bad" "$app_log"; then
    why="${why:+$why; }$(grep -E -m 1 "$bad" "$app_log" | cut -c1-160)"
    status=1
  fi
  if [[ "$ex" != abort && "$ex" != bench ]]; then
    if [[ -z "$(tmo 10 adb -s "$dev" shell pidof "$pkg" | tr -d '\r')" ]]; then
      why="${why:+$why; }process gone"
      status=1
    fi
  fi
  tmo 10 adb -s "$dev" shell am force-stop "$pkg" || true
  local secs=$((SECONDS - t0))
  if [[ $status -eq 0 ]]; then
    echo "PASS $ex $dev api=$api ${secs}s" | tee -a "$SUMMARY"
  else
    echo "FAIL $ex $dev api=$api ($why) log: $log" | tee -a "$SUMMARY"
  fi
  return $status
}

if [[ $BUILD -eq 1 ]]; then
  for ex in "${EXAMPLES[@]}"; do
    echo "== build $ex =="
    if ! tmo 1200 "$SCRIPT_DIR/android-apk.sh" "$ex" > "$OUT_DIR/build-$ex.log" 2>&1; then
      tail -n 30 "$OUT_DIR/build-$ex.log" >&2
      echo "FAIL $ex build (see $OUT_DIR/build-$ex.log)" | tee -a "$SUMMARY"
      exit 1
    fi
    grep '^so \|^apk bytes' "$OUT_DIR/build-$ex.log" || true
  done
fi

FAIL=0
for dev in "${SERIALS[@]}"; do
  for ex in "${EXAMPLES[@]}"; do
    run_one "$dev" "$ex" || FAIL=1
  done
done
echo "== apk-smoke results =="
cat "$SUMMARY"
echo "$(grep -c '^PASS' "$SUMMARY" || true) passed, $(grep -c '^FAIL' "$SUMMARY" || true) failed"
exit $FAIL
