#!/usr/bin/env bash
# Unified CLI front end for opraying/jni (objc2-build.sh / win32-build.sh analogue).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

usage() {
  cat <<'USAGE'
Usage:
  ./scripts/jni-build.sh generate [Pkg ...] [--with-deps] [-j N|--jobs N] [--force] [--readmes] [--jar PATH]
  ./scripts/jni-build.sh check    [Pkg ...]
  ./scripts/jni-build.sh test     [Pkg ...]
  ./scripts/jni-build.sh build    <path>
  ./scripts/jni-build.sh run      <path>
  ./scripts/jni-build.sh pack     [--generate] [--check] [-j N]
  ./scripts/jni-build.sh apk      [example]
  ./scripts/jni-build.sh device-test [android-test.sh args...]
  ./scripts/jni-build.sh bench

Subcommands:
  generate     Run JniGen to emit generated/<Pkg>/*.generated.mbt and symlinks.
               With no Pkg: default Android platform set with --with-deps -j 8.
               With --force: ignore generated/.run-stamp.
  check        Run ONE `moon check --deny-warn --target native` (whole module or named Pkg ...).
  test         Run host unit tests (default: JniEncode, JniTools, JniRuntime).
  build|run    Run `moon build|run <path> --target native`.
  pack         Build consumer source SDK tarball via scripts/pack-sdk.sh.
  apk          Build multi-ABI Android APK via scripts/android-apk.sh.
  device-test  Run emulator CheckJNI tests via scripts/android-test.sh.
  bench        Run emulator release microbenchmark via scripts/android-bench.sh.

See BUILD.md for details and caching.
USAGE
}

if [[ $# -eq 0 ]]; then
  usage
  exit 1
fi

CMD="$1"
shift

strip_pkg_prefix() {
  local p="$1"
  p="${p#opraying/jni/}"
  p="${p#jni/}"
  echo "${p}"
}

DEFAULT_GEN_PKGS=(JavaLang AndroidOs AndroidContent AndroidView AndroidWidget AndroidApp)

case "${CMD}" in
  generate)
    FORCE=0
    READMES=0
    WITH_DEPS=0
    JOBS=""
    EXTRA_ARGS=()
    PKGS=()
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --force)
          FORCE=1
          shift
          ;;
        --readmes)
          READMES=1
          shift
          ;;
        --with-deps)
          WITH_DEPS=1
          shift
          ;;
        -j|--jobs)
          if [[ $# -lt 2 ]]; then
            echo "error: $1 requires an integer" >&2
            exit 1
          fi
          JOBS="$2"
          shift 2
          ;;
        -j*)
          JOBS="${1#-j}"
          shift
          ;;
        --jobs=*)
          JOBS="${1#--jobs=}"
          shift
          ;;
        --jar|--jar-list)
          if [[ $# -lt 2 ]]; then
            echo "error: $1 requires a path" >&2
            exit 1
          fi
          EXTRA_ARGS+=("$1" "$2")
          shift 2
          ;;
        --merge-scc|--null-report)
          EXTRA_ARGS+=("$1")
          shift
          ;;
        -h|--help)
          usage
          exit 0
          ;;
        -*)
          echo "jni-build: unknown flag '$1'" >&2
          usage >&2
          exit 1
          ;;
        *)
          PKGS+=("$(strip_pkg_prefix "$1")")
          shift
          ;;
      esac
    done
    if [[ "${READMES}" -eq 1 ]]; then
      moon run JniGen --target native -- --readmes
      exit 0
    fi
    if [[ "${FORCE}" -eq 1 ]]; then
      rm -f generated/.run-stamp
    fi
    gen_args=(generate)
    if [[ ${#PKGS[@]} -eq 0 ]]; then
      gen_args+=("${DEFAULT_GEN_PKGS[@]}" --with-deps)
      [[ -z "${JOBS}" ]] && JOBS=8
    else
      gen_args+=("${PKGS[@]}")
      [[ "${WITH_DEPS}" -eq 1 ]] && gen_args+=(--with-deps)
    fi
    if [[ -n "${JOBS}" ]]; then
      gen_args+=(-j "${JOBS}")
    fi
    if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
      gen_args+=("${EXTRA_ARGS[@]}")
    fi
    moon run JniGen --target native --release -- "${gen_args[@]}"
    ;;
  check)
    PKGS=()
    for a in "$@"; do
      case "$a" in
        -h|--help) usage; exit 0 ;;
        *) PKGS+=("$(strip_pkg_prefix "$a")") ;;
      esac
    done
    if [[ ${#PKGS[@]} -eq 0 ]]; then
      moon check --deny-warn --target native
    else
      moon check --deny-warn --target native "${PKGS[@]}"
    fi
    ;;
  test)
    if [[ $# -eq 0 ]]; then
      moon test --target native -p opraying/jni/JniEncode -p opraying/jni/JniTools -p opraying/jni/JniRuntime
    else
      args=()
      for p in "$@"; do
        if [[ "${p}" == "-h" || "${p}" == "--help" ]]; then
          usage
          exit 0
        fi
        args+=(-p "opraying/jni/$(strip_pkg_prefix "${p}")")
      done
      moon test --target native "${args[@]}"
    fi
    ;;
  build)
    moon build "$@" --target native
    ;;
  run)
    moon run "$@" --target native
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
