#!/bin/sh
# Generate the Wear OS Jetpack bindings (wear, tiles, protolayout, watchface,
# complications) from local Maven artifacts.
#   gen-wearos.sh [-j N] [Pkg ...]
# Inputs: JNI_WEAROS_DIRS, a colon-separated list of directories holding
# the .aar/.jar artifacts and their -sources.jar files (not vendored here).
# Default: ../../mbt-platforms/deps/wearos, wearos-transitive, androidx, and
# androidx-transitive relative to the repo root.
# Run after the platform packages are generated (shell packages are shared).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/wearos-env.sh"

JOBS=8
PKGS=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -j) JOBS="$2"; shift 2 ;;
    *) PKGS="$PKGS $1"; shift ;;
  esac
done
if [ -z "$PKGS" ]; then
  PKGS="AndroidxWearWidget AndroidxWearTiles AndroidxWearProtolayout AndroidxWearProtolayoutExpression AndroidxWearWatchface AndroidxWearWatchfaceStyle AndroidxWearWatchfaceComplicationsData AndroidxWearWatchfaceComplicationsDatasource"
fi

mkdir -p "$JNI_ROOT/out"
LIST="$JNI_ROOT/out/wearos-jars.txt"
wearos_jar_list > "$LIST"
cd "$JNI_ROOT"
for p in $PKGS; do
  rm -f "$p"/*.generated.mbt "generated/$p"/*.generated.mbt
done
rm -f generated/.run-stamp
# shellcheck disable=SC2086
env -u MOON_CC -u MOON_AR -u JNI_TARGET \
  moon run --target native JniGen -- generate --jar-list "$LIST" $PKGS -j "$JOBS"

# moon is layout-sensitive: the formatter's output is the canonical form.
# Normalise everything the generator wrote (moon.pkg files and
# generated/**/*.generated.mbt) with moonfmt.
./scripts/check-fmt.sh write >/dev/null
