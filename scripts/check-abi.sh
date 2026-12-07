#!/usr/bin/env bash
# Multi-ABI build gate (no device needed):
#   check-abi.sh [ABI ...]     (default: arm64-v8a x86_64 armeabi-v7a)
# For each ABI:
#   1. builds the JniRuntime device-test library and links it with
#      -Wl,--no-undefined (android-test.sh --build-only),
#   2. checks the ELF class and machine of the .so,
#   3. checks the FFI: every JniRuntime/*.c is compiled for the ABI against
#      the prototypes moonc emitted for the MoonBit externs. A conflicting
#      type is an ABI mismatch that LP64 hides (a 64-bit MoonBit type for a
#      32-bit C pointer or long, for example).
# Only arm64-v8a runs on this host's emulators; see BUILD.md "Multi-ABI".
set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"
cd "$JNI_ROOT"
ABIS=("$@")
[[ ${#ABIS[@]} -gt 0 ]] || ABIS=(arm64-v8a x86_64 armeabi-v7a)
READELF="$ANDROID_NDK_PREBUILT/bin/llvm-readelf"
FAIL=0
for abi in "${ABIS[@]}"; do
  case "$abi" in
    arm64-v8a) dir=android-arm64 class=ELF64 machine=AArch64 ;;
    x86_64) dir=android-x86_64 class=ELF64 machine=X86-64 ;;
    armeabi-v7a) dir=android-armv7 class=ELF32 machine=ARM ;;
    *) echo "check-abi: unknown ABI $abi" >&2; exit 1 ;;
  esac
  echo "== $abi =="
  log="out/abi/build-$abi.log"
  mkdir -p out/abi
  if ! "$SCRIPT_DIR/android-test.sh" --abi "$abi" --build-only > "$log" 2>&1; then
    tail -n 20 "$log"
    echo "FAIL $abi build/link (see $log)"
    FAIL=1
    continue
  fi
  so="out/abi/libmbt_device.$abi.so"
  hdr=$("$READELF" -h "$so")
  if ! grep -q "Class: *$class" <<<"$hdr" || ! grep -q "Machine: *.*$machine" <<<"$hdr"; then
    echo "FAIL $abi: $so is not $class $machine"
    FAIL=1
    continue
  fi
  # moonc's prototypes for the jni_* externs, from the generated test C.
  protos="out/abi/protos-$abi.h"
  python3 - "$protos" _build/"$dir"/native/release/test/JniRuntime/*.c <<'PY'
import re, sys
out, *srcs = sys.argv[1:]
seen = {}
for path in srcs:
    for line in open(path, encoding="utf-8", errors="replace"):
        s = line.strip()
        m = re.match(r"^[A-Za-z_][\w\s\*]*?\b((?:jni|mbt_jni)_\w+)\((.*)\);$", s)
        if not m or "{" in s:
            continue
        # Closure types are opaque structs to moonc and typedefs in C.
        s = re.sub(r"struct _M0\w+\*", "void*", s)
        s = re.sub(r"(\w+)\(\*\)\(void\*\)", r"\1(*)(void*)", s)
        seen.setdefault(m.group(1), s)
with open(out, "w") as f:
    for name in sorted(seen):
        f.write(seen[name] + "\n")
print("%d moonc prototypes" % len(seen))
PY
  bad=0
  for c in JniRuntime/*.c; do
    if ! ANDROID_ABI="$abi" JNI_TARGET=android "$SCRIPT_DIR/android-cc/cc" -fsyntax-only \
      -I JniRuntime -I "$MOON_TOOLCHAIN_ROOT/include" \
      -include "$MOON_TOOLCHAIN_ROOT/include/moonbit.h" -include "$protos" \
      "$c" > "out/abi/ffi-$abi.log" 2>&1; then
      grep -E "error|note: previous" "out/abi/ffi-$abi.log" | head -n 10
      bad=1
    fi
  done
  if [[ $bad -ne 0 ]]; then
    echo "FAIL $abi: FFI prototype mismatch"
    FAIL=1
    continue
  fi
  echo "PASS $abi $(wc -c < "$so" | tr -d ' ') bytes ($class $machine, --no-undefined, FFI prototypes match)"
done
exit $FAIL
