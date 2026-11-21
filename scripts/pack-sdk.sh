#!/usr/bin/env bash
# Build a consumer-facing source SDK tarball that includes generated/ bindings
# with relative symlinks preserved (mbt-objc2 / mbt-win32 scripts/pack-sdk.sh analogue).
#
# Consumers do NOT need JniTools, JniGen, JniHostGen, or android.jar to type-check
# against opraying/jni.
#
# Usage:
#   ./scripts/pack-sdk.sh                 # pack current tree (requires generated/)
#   ./scripts/pack-sdk.sh --dereference   # dereference symlinks
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DEREFERENCE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dereference|-L) DEREFERENCE=1; shift ;;
    -h|--help)
      sed -n '2,10p' "$0"
      exit 0
      ;;
    *)
      echo "pack-sdk: unknown arg '$1'" >&2
      exit 1
      ;;
  esac
done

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
TMP="$(mktemp -d "${TMPDIR:-/tmp}/jni-pack.XXXXXX")"
STAGE="${TMP}/${NAME}"
trap 'rm -rf "${TMP}"' EXIT

if [[ ! -d generated/JavaLang ]]; then
  echo "pack-sdk: generated/ missing; run ./scripts/jni-build.sh generate first" >&2
  exit 1
fi

echo "==> staging ${STAGE}"
mkdir -p "${STAGE}"

for top_file in moon.mod .moonignore LICENSE README.md AGENTS.md BUILD.md; do
  if [[ -e "${top_file}" ]]; then
    cp -a "${top_file}" "${STAGE}/"
  fi
done

cp -a scripts JniRuntime JniEncode JniUi generated "${STAGE}/"

# Copy every generated Java/Android package directory (preserving symlinks into ../generated/<Pkg>/)
for pkg_file in */moon.pkg; do
  pkg="${pkg_file%%/*}"
  case "${pkg}" in
    JniTools|JniGen|JniHostGen|JniHarness|JniRuntime|JniEncode|JniUi|examples) continue ;;
  esac
  cp -a "${pkg}" "${STAGE}/"
done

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

mkdir -p "${OUT_ROOT}"
if [[ "${DEREFERENCE}" -eq 1 ]]; then
  tar -chzf "${TARBALL}" -C "${TMP}" "${NAME}"
else
  tar -czf "${TARBALL}" -C "${TMP}" "${NAME}"
fi
SIZE="$(du -h "${TARBALL}" | awk '{print $1}')"
echo "==> packed ${TARBALL} (${SIZE})"
