#!/usr/bin/env bash
# Run host package tests under Clang ASan+UBSan (`address`) and/or TSan (`thread`).
# Usage:
#   ./scripts/sanitize.sh [address|thread|all] [pkg ...]
# Default packages: JniRuntime JniEncode JniTools JniHarness JniHostGen
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

modes=()
if [[ $# -gt 0 ]]; then
  case "$1" in
    address|thread)
      modes=("$1")
      shift
      ;;
    all)
      modes=(address thread)
      shift
      ;;
  esac
fi
[[ ${#modes[@]} -eq 0 ]] && modes=(address thread)

pkgs=("$@")
[[ ${#pkgs[@]} -eq 0 ]] && pkgs=(JniRuntime JniEncode JniTools JniHarness JniHostGen)

# Bound each package run so a deadlock/hang fails fast (JNI_SANITIZE_TIMEOUT, default 300s).
limit=()
if command -v timeout >/dev/null 2>&1; then
  limit=(timeout -k 10 "${JNI_SANITIZE_TIMEOUT:-300}")
fi

fail=0
for san in "${modes[@]}"; do
  for p in "${pkgs[@]}"; do
    p="${p#opraying/jni/}"
    p="${p#jni/}"
    if [[ "$san" == "address" ]]; then
      asan_opts="abort_on_error=1:halt_on_error=1"
      if [[ "$(uname -s)" == "Darwin" ]]; then
        asan_opts="detect_leaks=0:${asan_opts}"
      fi
      out="$(JNI_SANITIZE=$san \
        ASAN_OPTIONS="${ASAN_OPTIONS:-$asan_opts}" \
        UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}" \
        MOON_CC="$PWD/scripts/sanitize-cc/cc" \
        ${limit[@]+"${limit[@]}"} moon test -p "opraying/jni/$p" --target native --target-dir "_build/san-$san" 2>&1)"
    else
      out="$(JNI_SANITIZE=$san \
        TSAN_OPTIONS="${TSAN_OPTIONS:-halt_on_error=1}" \
        MOON_CC="$PWD/scripts/sanitize-cc/cc" \
        ${limit[@]+"${limit[@]}"} moon test -p "opraying/jni/$p" --target native --target-dir "_build/san-$san" 2>&1)"
    fi
    rc=$?
    [[ $rc -eq 124 ]] && out+=$'\n'"timed out after ${JNI_SANITIZE_TIMEOUT:-300}s"
    total="$(printf '%s\n' "$out" | grep -E 'Total tests' | tail -1 || true)"
    reports="$(printf '%s\n' "$out" | grep -cE 'WARNING: ThreadSanitizer|ERROR: AddressSanitizer|runtime error:|SUMMARY: (Address|UndefinedBehavior|Thread)Sanitizer' || true)"
    echo "$san $p: ${total:-ERROR (exit=$rc)} reports=${reports}"
    if [[ $rc -ne 0 || -z "$total" || "$total" != *"failed: 0."* || "$reports" != "0" ]]; then
      printf '%s\n' "$out" | grep -E -A25 'WARNING: ThreadSanitizer|ERROR: AddressSanitizer|runtime error:|SUMMARY:|timed out after|Failure\(|Error:|FAILED|fatal error' | head -80
      if ! printf '%s\n' "$out" | grep -qE 'WARNING: ThreadSanitizer|ERROR: AddressSanitizer|runtime error:|SUMMARY:|timed out after|Failure\(|Error:|FAILED|fatal error'; then
        printf '%s\n' "$out" | tail -40
      fi
      fail=1
    fi
  done
done
exit "$fail"
