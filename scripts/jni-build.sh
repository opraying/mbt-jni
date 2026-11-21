#!/usr/bin/env bash
# Unified CLI front end for opraying/jni (objc2-build.sh / win32-build.sh analogue).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

usage() {
  cat <<'USAGE'
Usage:
  ./scripts/jni-build.sh generate [Pkg...] [--with-deps] [-j N] [--readmes] [--jar PATH]
  ./scripts/jni-build.sh check [Pkg...]
  ./scripts/jni-build.sh test [Pkg...]
  ./scripts/jni-build.sh apk [example]
  ./scripts/jni-build.sh device-test [android-test.sh args...]
  ./scripts/jni-build.sh bench
  ./scripts/jni-build.sh pack [pack-sdk.sh args...]

Subcommands:
  generate     Run JniGen to emit generated/<Pkg>/*.generated.mbt and symlinks.
  check        Run `moon check --deny-warn --target native` (all or given packages).
  test         Run host unit tests (default: JniEncode, JniTools, JniRuntime).
  apk          Build multi-ABI Android APK via scripts/android-apk.sh.
  device-test  Run emulator CheckJNI tests via scripts/android-test.sh.
  bench        Run emulator release microbenchmark via scripts/android-bench.sh.
  pack         Build consumer source SDK tarball via scripts/pack-sdk.sh.

See BUILD.md for details and caching.
USAGE
}

if [[ $# -eq 0 ]]; then
  usage
  exit 1
fi

CMD="$1"
shift

case "${CMD}" in
  generate)
    if [[ $# -eq 0 ]]; then
      moon run JniGen --target native -- JavaLang AndroidOs AndroidContent AndroidView AndroidWidget AndroidApp --with-deps -j 8
    else
      moon run JniGen --target native -- "$@"
    fi
    ;;
  check)
    if [[ $# -eq 0 ]]; then
      moon check --deny-warn --target native
    else
      for p in "$@"; do
        moon check --deny-warn --target native "${p}"
      done
    fi
    ;;
  test)
    if [[ $# -eq 0 ]]; then
      moon test --target native -p opraying/jni/JniEncode -p opraying/jni/JniTools -p opraying/jni/JniRuntime
    else
      args=()
      for p in "$@"; do
        if [[ "${p}" == opraying/jni/* ]]; then
          args+=(-p "${p}")
        else
          args+=(-p "opraying/jni/${p}")
        fi
      done
      moon test --target native "${args[@]}"
    fi
    ;;
  apk)
    exec ./scripts/android-apk.sh "$@"
    ;;
  device-test)
    exec ./scripts/android-test.sh "$@"
    ;;
  bench)
    exec ./scripts/android-bench.sh "$@"
    ;;
  pack)
    exec ./scripts/pack-sdk.sh "$@"
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    echo "jni-build: unknown command '${CMD}'" >&2
    usage
    exit 1
    ;;
esac
