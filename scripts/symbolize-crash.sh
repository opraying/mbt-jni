#!/bin/sh
# Symbolize a last_crash.json report or adb logcat/tombstone against a
# native-debug-symbols.zip (Play Console format) or unstripped .so file.
# Usage: symbolize-crash.sh <symbols.zip|lib.so> <crash.json|log.txt> [abi]
set -eu

if [ "$#" -lt 2 ]; then
  echo "usage: symbolize-crash.sh <symbols.zip|lib.so> <crash.json|log.txt> [abi]" >&2
  exit 1
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

SYMS_INPUT=$1
CRASH_INPUT=$2
ABI=${3:-arm64-v8a}

SYM_BIN="${ANDROID_NDK_PREBUILT}/bin/llvm-symbolizer"
if [ ! -x "$SYM_BIN" ]; then
  echo "symbolize-crash: llvm-symbolizer not found at $SYM_BIN" >&2
  exit 1
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jni-sym.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

python3 - "$SYM_BIN" "$SYMS_INPUT" "$CRASH_INPUT" "$ABI" "$WORK" <<'PY'
import json
import os
import re
import subprocess
import sys
import zipfile

sym_bin, syms_input, crash_input, abi, work = sys.argv[1:6]

libs = {}
if syms_input.endswith(".zip"):
    with zipfile.ZipFile(syms_input, "r") as zf:
        for name in zf.namelist():
            if name.startswith(abi + "/") and name.endswith(".so"):
                base = os.path.basename(name)
                dest = os.path.join(work, base)
                with open(dest, "wb") as out:
                    out.write(zf.read(name))
                libs[base] = dest
else:
    libs[os.path.basename(syms_input)] = syms_input

raw = open(crash_input, encoding="utf-8", errors="replace").read()
frames = []

try:
    doc = json.loads(raw)
    print(f"kind={doc.get('kind', '?')} reason={doc.get('reason', '?')}")
    for f in doc.get("frames", []):
        if isinstance(f, dict) and "offset" in f:
            frames.append((f.get("lib", ""), f["offset"]))
        elif isinstance(f, str):
            print(f"  java: {f}")
except Exception:
    # Fallback: parse logcat lines like "moonbit at libmbt_abort.so+0x12345"
    for m in re.finditer(r"([A-Za-z0-9_.-]+\.so)\+(0x[0-9a-fA-F]+)", raw):
        frames.append((m.group(1), m.group(2)))

if not frames:
    print("symbolize-crash: no native frames found")
    sys.exit(0)

for idx, (lib, off) in enumerate(frames):
    so_path = libs.get(lib)
    if so_path is None and len(libs) == 1 and (lib.startswith("libmbt_") or lib.startswith("libholt_")):
        so_path = next(iter(libs.values()))
    if so_path is None:
        print(f"  #{idx:02d} {lib}+{off} (no debug symbols)")
        continue
    res = subprocess.run(
        [sym_bin, "--obj=" + so_path, "--functions=linkage", "--inlines", off],
        capture_output=True,
        text=True,
    )
    lines = [l.strip() for l in res.stdout.splitlines() if l.strip()]
    if len(lines) >= 2:
        pairs = []
        for i in range(0, len(lines) - 1, 2):
            pairs.append(f"{lines[i]} @ {lines[i + 1]}")
        print(f"  #{idx:02d} {lib}+{off} -> " + " <= ".join(pairs))
    else:
        print(f"  #{idx:02d} {lib}+{off} -> {res.stdout.strip() or '?'}")
PY
