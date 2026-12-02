#!/usr/bin/env bash
# Build a consumer-facing source SDK tarball that includes generated/ bindings
# with relative symlinks preserved (mbt-objc2 / mbt-win32 scripts/pack-sdk.sh analogue).
#
# Consumers do NOT need JniTools, JniGen, JniHostGen, or android.jar to type-check
# against opraying/jni.
#
# Usage:
#   ./scripts/pack-sdk.sh                 # pack current tree (requires generated/)
#   ./scripts/pack-sdk.sh --generate      # run jni-build.sh generate first
#   ./scripts/pack-sdk.sh --check         # verify tree + 0-warning check before pack
#   ./scripts/pack-sdk.sh --dereference   # dereference symlinks
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DO_GENERATE=0
DO_CHECK=0
DEREFERENCE=0
JOBS=8
while [[ $# -gt 0 ]]; do
  case "$1" in
    --generate) DO_GENERATE=1; shift ;;
    --check) DO_CHECK=1; shift ;;
    -j|--jobs) JOBS="$2"; shift 2 ;;
    -j*) JOBS="${1#-j}"; shift ;;
    --jobs=*) JOBS="${1#--jobs=}"; shift ;;
    --dereference|-L) DEREFERENCE=1; shift ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      echo "pack-sdk: unknown arg '$1'" >&2
      exit 1
      ;;
  esac
done

if [[ "${DO_GENERATE}" -eq 1 ]]; then
  echo "==> generate -j ${JOBS}"
  ./scripts/jni-build.sh generate -j "${JOBS}"
fi

if [[ "${DO_CHECK}" -eq 1 ]]; then
  echo "==> check-tree + jni-build.sh check"
  ./scripts/check-tree.sh
  ./scripts/jni-build.sh check
fi

VERSION="$(python3 - <<'PY'
import re
text = open("moon.mod", encoding="utf-8").read()
m = re.search(r'version\s*=\s*"([^"]+)"', text)
print(m.group(1) if m else "0.0.0")
PY
)"
NAME="jni-${VERSION}"
OUT_ROOT="_release"
TARBALL="${OUT_ROOT}/${NAME}.tar.gz"
mkdir -p "${OUT_ROOT}"
TMP="$(mktemp -d "${OUT_ROOT}/.pack.XXXXXX")"
STAGE="${TMP}/${NAME}"
trap 'rm -rf "${TMP}"' EXIT

if [[ ! -d generated/JavaLang ]]; then
  echo "pack-sdk: generated/ missing; run ./scripts/jni-build.sh generate first" >&2
  exit 1
fi

echo "==> staging ${STAGE}"
mkdir -p "${STAGE}"

COPY_LIST=()
for top_file in moon.mod .moonignore LICENSE README.md AGENTS.md BUILD.md; do
  if [[ -e "${top_file}" ]]; then
    COPY_LIST+=("${top_file}")
  fi
done
COPY_LIST+=(scripts JniRuntime JniEncode JniUi generated)
for pkg_file in */moon.pkg; do
  pkg="${pkg_file%%/*}"
  case "${pkg}" in
    JniTools|JniGen|JniHostGen|JniHarness|JniRuntime|JniEncode|JniUi|examples) continue ;;
  esac
  COPY_LIST+=("${pkg}")
done
cp -a "${COPY_LIST[@]}" "${STAGE}/"
rm -rf \
  "${STAGE}/generated/.git" \
  "${STAGE}/generated/.param-cache" \
  "${STAGE}/generated/.param-part-"* \
  "${STAGE}/generated/.refs-"* \
  "${STAGE}/generated/.imports-"* \
  "${STAGE}/generated/.run-stamp" \
  "${STAGE}/generated/.layer-cache" \
  2>/dev/null || true

# Strip in-repo JniHarness device test references from staged packages so external
# consumers resolve without JniHarness.
python3 - "${STAGE}" <<'PY'
import glob, os, re, sys

stage = sys.argv[1]
for f in glob.glob(os.path.join(stage, "*", "*_device_test.mbt")):
    os.remove(f)
for pkgfile in glob.glob(os.path.join(stage, "*", "moon.pkg")):
    src = open(pkgfile, encoding="utf-8").read()
    dst = re.sub(r'^[ \t]*"opraying/jni/JniHarness",[ \t]*\n', '', src, flags=re.M)
    dst = re.sub(r'import\s*\{\s*\}\s*for\s*"test"\s*\n*', '', dst)
    if dst != src:
        with open(pkgfile, "w", encoding="utf-8") as f:
            f.write(dst)
PY

if [[ "${DEREFERENCE}" -eq 1 ]]; then
  if command -v pigz >/dev/null 2>&1; then
    tar -chf - -C "${TMP}" "${NAME}" | pigz -1 > "${TARBALL}"
  else
    GZIP=-1 tar -chzf "${TARBALL}" -C "${TMP}" "${NAME}"
  fi
else
  if command -v pigz >/dev/null 2>&1; then
    tar -cf - -C "${TMP}" "${NAME}" | pigz -1 > "${TARBALL}"
  else
    GZIP=-1 tar -czf "${TARBALL}" -C "${TMP}" "${NAME}"
  fi
fi
SIZE="$(du -h "${TARBALL}" | awk '{print $1}')"
echo "==> packed ${TARBALL} (${SIZE})"
