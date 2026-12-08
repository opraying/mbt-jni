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
  ./scripts/jni-build.sh extern-abi
  ./scripts/jni-build.sh publish-check
  ./scripts/jni-build.sh apk      [example]
  ./scripts/jni-build.sh aab      [example]
  ./scripts/jni-build.sh apk-smoke [-s SERIAL]... [--no-build] [example ...]
  ./scripts/jni-build.sh check-abi [ABI ...]
  ./scripts/jni-build.sh device-test [android-test.sh args...]
  ./scripts/jni-build.sh device-test --all [android-test.sh args...]
  ./scripts/jni-build.sh bench

Subcommands:
  generate     Run JniGen to emit generated/<Pkg>/*.generated.mbt and symlinks.
               With no Pkg: default Android platform set with --with-deps -j 8.
               With --force: ignore generated/.run-stamp.
  check        Run ONE `moon check --deny-warn --target native` (whole module or named Pkg ...).
  test         Run host unit tests (default: JniEncode, JniTools, JniRuntime).
  build|run    Run `moon build|run <path> --target native`.
  pack         Build consumer source SDK tarball via scripts/pack-sdk.sh.
  publish-check
               Run check-tree, 0-warning check, stub presence, and .moonignore dry run.
  apk          Build multi-ABI Android APK via scripts/android-apk.sh.
  aab          Build multi-ABI Android App Bundle (.aab) via scripts/android-aab.sh.
  apk-smoke    Build, install and drive every example on each online emulator
               (CheckJNI on, bounded timeouts) via scripts/apk-smoke.sh.
  check-abi    Build + strict-link the runtime for arm64-v8a, x86_64 and
               armeabi-v7a and check the FFI prototypes per ABI (scripts/check-abi.sh).
  device-test  Run emulator CheckJNI tests via scripts/android-test.sh.
               --all: every package with *_device_test.mbt, one summary
               (each package bounded by JNI_DEVICE_TIMEOUT seconds, default 900).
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

DEFAULT_GEN_PKGS=(JavaLang Android AndroidOs AndroidContent AndroidContentPm AndroidView AndroidViewAccessibility AndroidViewAnimation AndroidViewInputmethod AndroidWindow AndroidWidget AndroidApp AndroidAnimation AndroidGraphics AndroidGraphicsFonts AndroidUtil JavaUtil JavaIo JavaNet JavaNio JavaNioCharset JavaNioFile JavaxNetSsl JavaSecurity JavaxCrypto JavaxCryptoSpec AndroidSecurityKeystore AndroidIcuText AndroidIcuNumber OrgJson AndroidText AndroidTextStyle AndroidTextMethod AndroidGraphicsDrawable AndroidContentRes AndroidNet AndroidNetNsd AndroidWebkit AndroidMedia AndroidMediaSession AndroidLocation AndroidProvider AndroidDatabase AndroidDatabaseSqlite AndroidBluetooth AndroidBluetoothLe AndroidHardwareBiometrics AndroidHardwareCamera2 AndroidHardwareCamera2Params AndroidNfc AndroidNfcTech AndroidSpeech AndroidSpeechTts)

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
    # moon is layout-sensitive: the formatter's output is the canonical form.
    # Normalise everything the generator wrote (moon.pkg files and
    # generated/**/*.generated.mbt) with moonfmt.
    ./scripts/check-fmt.sh write >/dev/null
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
  aab)
    exec ./scripts/android-aab.sh "$@"
    ;;
  apk-smoke)
    exec ./scripts/apk-smoke.sh "$@"
    ;;
  check-abi)
    exec ./scripts/check-abi.sh "$@"
    ;;
  device-test)
    if [[ "${1:-}" != "--all" ]]; then
      exec ./scripts/android-test.sh "$@"
    fi
    shift
    mkdir -p out/device-test-logs
    total=0
    failed=0
    bad=()
    for pkg in $(ls ./*/*_device_test.mbt | cut -d/ -f2 | sort -u); do
      log="out/device-test-logs/all-${pkg}.log"
      echo "== device-test ${pkg} =="
      # perl alarm: macOS has no timeout(1).
      if perl -e 'alarm shift; exec @ARGV or die' "${JNI_DEVICE_TIMEOUT:-900}" \
        ./scripts/android-test.sh -p "opraying/jni/${pkg}" "$@" > "${log}" 2>&1; then
        rc=0
      else
        rc=1
      fi
      line=$(grep -E '^[0-9]+ ran, [0-9]+ failed$' "${log}" | tail -n 1 || true)
      if [[ -z "${line}" ]]; then
        line="0 ran, 1 failed"
        rc=1
      fi
      echo "${pkg}: ${line}"
      total=$((total + ${line%% ran*}))
      n_bad=${line#*, }
      failed=$((failed + ${n_bad%% failed}))
      if [[ ${rc} -ne 0 ]]; then
        bad+=("${pkg}")
        grep '^FAIL ' "${log}" || tail -n 5 "${log}"
      fi
    done
    echo "device-test --all: ${total} ran, ${failed} failed${bad[*]:+ (${bad[*]})}"
    [[ ${#bad[@]} -eq 0 ]]
    ;;
  bench)
    exec ./scripts/android-bench.sh "$@"
    ;;
  pack)
    exec ./scripts/pack-sdk.sh "$@"
    ;;
  extern-abi)
    node scripts/check-c-extern-abi.mjs "$@"
    ;;
  publish-check)
    if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
      usage
      exit 0
    fi
    echo "==> 1. tree integrity check"
    ./scripts/check-tree.sh
    echo "==> 1b. C extern ABI check"
    node scripts/check-c-extern-abi.mjs
    echo "==> 2. 0-warning check"
    ./scripts/jni-build.sh check
    echo "==> 3. verify generated stubs & .moonignore dry run"
    test -d generated/JavaLang
    test -d generated/stubs
    rm -rf _build/publish-check
    mkdir -p _build/publish-check
    moon package --list --target-dir _build/publish-check 2>&1 | python3 -c '
import sys
files = [
    l.strip()
    for l in sys.stdin
    if l.strip()
    and not l.startswith(("Running ", "Finished.", "Check passed", "Package to "))
]
assert files, "publish-check: moon package --list returned empty"
leaks = [f for f in files if f.startswith(("JniTools/", "JniGen/", "JniHostGen/", "examples/"))]
assert not leaks, f"publish-check: excluded paths leaked into package: {leaks[:10]}"
assert any(f.startswith("generated/") or f.endswith(".generated.mbt") for f in files), "publish-check: generated bindings missing from moon package --list"
print(f"publish-check: ok ({len(files)} files in moon package --list)")
'
    rm -rf _build/publish-check
    ;;
  fmt)
    ./scripts/check-fmt.sh write
    ;;
  fmt-check)
    ./scripts/check-fmt.sh check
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
