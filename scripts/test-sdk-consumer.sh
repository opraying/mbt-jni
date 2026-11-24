#!/usr/bin/env bash
# End-to-end external SDK consumer verification.
#
# Steps:
#   1. Packs (or reuses with --no-pack) _release/jni-<ver>.tar.gz
#   2. Unpacks the tarball into a clean temp directory (no JniTools, no android.jar)
#   3. Creates a minimal standalone MoonBit consumer project wired via moon.work
#      depending on opraying/jni@<ver> and importing JniRuntime, JniUi, AndroidApp
#   4. Runs `moon check --deny-warn --target native .`
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DO_PACK=1
for arg in "$@"; do
  case "${arg}" in
    --no-pack) DO_PACK=0 ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *)
      echo "test-sdk-consumer: unknown arg '${arg}'" >&2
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
TARBALL="_release/${NAME}.tar.gz"

if [[ "${DO_PACK}" -eq 1 || ! -f "${TARBALL}" ]]; then
  echo "==> 1. Packing SDK tarball"
  ./scripts/pack-sdk.sh
else
  echo "==> 1. Reusing existing ${TARBALL}"
fi

if [[ ! -f "${TARBALL}" ]]; then
  echo "error: expected tarball ${TARBALL} not found" >&2
  exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/jni-sdk-consumer.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

echo "==> 2. Unpacking ${TARBALL} into ${TMP}"
tar -xzf "${TARBALL}" -C "${TMP}"

SDK_DIR="${TMP}/${NAME}"
for required in \
  "${SDK_DIR}/moon.mod" \
  "${SDK_DIR}/.moonignore" \
  "${SDK_DIR}/LICENSE" \
  "${SDK_DIR}/scripts/prebuild.mjs" \
  "${SDK_DIR}/scripts/prebuild.py" \
  "${SDK_DIR}/JniRuntime/moon.pkg" \
  "${SDK_DIR}/JniUi/moon.pkg" \
  "${SDK_DIR}/AndroidApp/moon.pkg" \
  "${SDK_DIR}/generated/AndroidApp"; do
  if [[ ! -e "${required}" ]]; then
    echo "error: unpacked SDK missing required path: ${required}" >&2
    exit 1
  fi
done

for excluded in JniTools JniGen JniHostGen JniHarness examples; do
  if [[ -d "${SDK_DIR}/${excluded}" ]]; then
    echo "error: unpacked SDK should not include ${excluded}/" >&2
    exit 1
  fi
done

echo "==> 3. Scaffolding standalone external consumer project"
CONSUMER_DIR="${TMP}/consumer"
mkdir -p "${CONSUMER_DIR}"

cat > "${TMP}/moon.work" <<EOF
members = [
  "${NAME}",
  "consumer",
]
EOF

cat > "${CONSUMER_DIR}/moon.mod" <<EOF
import {
  "opraying/jni@${VERSION}",
}

name = "jni_sdk_consumer"

version = "0.1.0"

preferred_target = "native"

supported_targets = "native"
EOF

cat > "${CONSUMER_DIR}/moon.pkg" <<'EOF'
import {
  "opraying/jni/JniRuntime",
  "opraying/jni/JniUi",
  "opraying/jni/AndroidApp",
}

supported_targets = "native"

options(
  "is-main": true,
)
EOF

cat > "${CONSUMER_DIR}/main.mbt" <<'EOF'
///|
fn screen() -> @JniUi.Node {
  @JniUi.column("root", [@JniUi.text("hello from opraying/jni", key="title")])
}

///|
fn on_create(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("sdk-consumer")
  ignore(@JniUi.mount(activity, screen()))
}

///|
fn main {
  @JniRuntime.app(@AndroidApp.life(on_create=on_create))
}
EOF

echo "==> 4. Verifying prebuild.mjs & prebuild.py from unpacked SDK (even when cwd=consumer)"
(
  cd "${CONSUMER_DIR}"
  if command -v node >/dev/null 2>&1; then
    prebuild_mjs_out="$(env -u MOON_MOD node "${SDK_DIR}/scripts/prebuild.mjs")"
    echo "prebuild.mjs output: ${prebuild_mjs_out}"
    prebuild_mjs_android="$(MOON_MOD="${CONSUMER_DIR}/moon.mod" JNI_TARGET=android node "${SDK_DIR}/scripts/prebuild.mjs")"
    printf '%s' "${prebuild_mjs_android}" | grep -q '"opraying/jni/JniRuntime"'
  fi
  if command -v python3 >/dev/null 2>&1; then
    prebuild_out="$(MOON_MOD="${CONSUMER_DIR}/moon.mod" python3 "${SDK_DIR}/scripts/prebuild.py")"
    echo "prebuild.py output: ${prebuild_out}"
  fi
)

echo "==> 5. Running moon check --deny-warn --target native . (no android.jar)"
(
  cd "${CONSUMER_DIR}"
  env -u ANDROID_JAR -u ANDROID_HOME moon check --deny-warn --target native .
)

echo "==> External SDK consumer test PASSED"
