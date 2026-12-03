#!/usr/bin/env bash
# Release & PR gate for opraying/jni (mbt-objc2 / mbt-win32 scripts/ci.sh analogue).
# Runs on any host (macOS / Linux):
#   1. Host unit tests (JniEncode, JniTools, JniRuntime)
#   2. Tree integrity check (./scripts/check-tree.sh)
#   3. 0-warning `moon check --deny-warn --target native` across core + generated + examples
#   4. minSdk API check of the runtime Java and stub classes (./scripts/check-min-sdk.sh;
#      bytecode against api-versions.xml when JNI_ANDROID_ENV is set, else a source denylist)
# Optional (need JNI_ANDROID_ENV):
#   --abi      multi-ABI strict link + FFI prototype check (./scripts/check-abi.sh)
#   --device   also run emulator CheckJNI device tests (./scripts/android-test.sh)
#   --smoke    build, install and drive the example apps on every online
#              emulator (./scripts/apk-smoke.sh)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

RUN_DEVICE=0
RUN_ABI=0
RUN_SMOKE=0
for arg in "$@"; do
  case "${arg}" in
    --device) RUN_DEVICE=1 ;;
    --abi) RUN_ABI=1 ;;
    --smoke) RUN_SMOKE=1 ;;
    -h|--help)
      sed -n '2,15p' "$0"
      exit 0
      ;;
    *)
      echo "ci.sh: unknown arg '${arg}'" >&2
      exit 1
      ;;
  esac
done

fail=0

echo "==> 1. tree integrity check"
./scripts/check-tree.sh || fail=1

echo "==> 1b. C extern ABI check"
node scripts/check-c-extern-abi.mjs || fail=1

echo "==> 1c. MoonBit idiom & overlay ratchet check"
node scripts/check-mbt-idioms.mjs || fail=1

echo "==> 1d. moonfmt (tracked MoonBit sources)"
./scripts/check-fmt.sh || fail=1

echo "==> 2. host unit tests (JniEncode, JniTools, JniRuntime)"
./scripts/jni-build.sh test || fail=1

echo "==> 2b. host C stub symbol parity check"
node scripts/check-host-stubs.mjs || fail=1

echo "==> 3. whole-module moon check --deny-warn --target native"
./scripts/jni-build.sh check || fail=1

echo "==> 4. minSdk API check (runtime Java + subclass stubs)"
./scripts/check-min-sdk.sh || fail=1

BASELINE_DIR="${API_BASELINE_DIR:-}"
if [[ -z "${BASELINE_DIR}" ]]; then
  BASELINE_PARENT="${PWD}/../../mbt-platforms/api-baselines/jni"
  if [[ -d "${BASELINE_PARENT}" ]]; then
    BASELINE_DIR="$(ls -1d "${BASELINE_PARENT}"/*/ 2>/dev/null | sort -V | tail -n 1 || true)"
    BASELINE_DIR="${BASELINE_DIR%/}"
  fi
fi
if [[ -n "${BASELINE_DIR}" && -d "${BASELINE_DIR}" ]]; then
  echo "==> 4b. API snapshot diff against ${BASELINE_DIR}"
  ./scripts/api-snapshot.sh diff "${BASELINE_DIR}" || fail=1
fi

echo "==> 4c. source-driven @jni_subclass host + JVM test"
./scripts/test-gen-jni-subclass.sh || fail=1

if [[ "${RUN_ABI}" -eq 1 ]]; then
  echo "==> 5. multi-ABI strict link + FFI prototypes"
  ./scripts/check-abi.sh || fail=1
fi

if [[ "${RUN_DEVICE}" -eq 1 ]]; then
  echo "==> 6. emulator CheckJNI device tests"
  ./scripts/android-test.sh || fail=1
fi

if [[ "${RUN_SMOKE}" -eq 1 ]]; then
  echo "==> 7. example apps end to end on every online emulator"
  ./scripts/apk-smoke.sh || fail=1
fi

exit "${fail}"
