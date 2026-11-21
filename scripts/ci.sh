#!/usr/bin/env bash
# Release & PR gate for opraying/jni (mbt-objc2 / mbt-win32 scripts/ci.sh analogue).
# Runs on any host (macOS / Linux):
#   1. Host unit tests (JniEncode, JniTools, JniRuntime)
#   2. Tree integrity check (./scripts/check-tree.sh)
#   3. 0-warning `moon check --deny-warn --target native` across core + generated + examples
# Optional:
#   --device   also run emulator CheckJNI device tests (./scripts/android-test.sh)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

RUN_DEVICE=0
for arg in "$@"; do
  case "${arg}" in
    --device) RUN_DEVICE=1 ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *)
      echo "ci.sh: unknown arg '${arg}'" >&2
      exit 1
      ;;
  esac
done

fail=0

echo "==> 1. host unit tests (JniEncode, JniTools, JniRuntime)"
for p in JniEncode JniTools JniRuntime; do
  out="$(moon test -p "opraying/jni/${p}" --target native 2>&1 || true)"
  line="$(echo "${out}" | grep -E 'Total tests' | tail -1 || true)"
  echo "test ${p}: ${line:-ERROR}"
  if [[ -z "${line}" || "${line}" != *"failed: 0."* ]]; then
    echo "${out}" | tail -40
    fail=1
  fi
done

echo "==> 2. tree integrity check"
./scripts/check-tree.sh || fail=1

echo "==> 3. moon check --deny-warn --target native (core + generated + examples)"
if ! out="$(moon check --deny-warn --target native 2>&1)"; then
  echo "CHECK FAIL:"
  echo "${out}" | tail -40
  fail=1
else
  echo "moon check ok (0 warnings)"
fi

if [[ "${RUN_DEVICE}" -eq 1 ]]; then
  echo "==> 4. emulator CheckJNI device tests"
  ./scripts/android-test.sh || fail=1
fi

exit "${fail}"
