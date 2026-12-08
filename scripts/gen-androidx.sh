#!/bin/sh
# Generate the androidx / Material bindings from local Maven artifacts.
#   gen-androidx.sh [-j N] [Pkg ...]
# Inputs: JNI_ANDROIDX_DIRS, a colon-separated list of directories holding
# the .aar/.jar artifacts and their -sources.jar files (not vendored here).
# Default: ../../mbt-platforms/deps/androidx and .../androidx-transitive
# relative to the repo root. Earlier directories win when two artifacts
# define the same class, so list the direct dependencies first.
# Run after the platform packages are generated (shell packages are shared).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/androidx-env.sh"

JOBS=8
PKGS=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -j) JOBS="$2"; shift 2 ;;
    *) PKGS="$PKGS $1"; shift ;;
  esac
done
if [ -z "$PKGS" ]; then
  PKGS="AndroidxCoreApp AndroidxCoreContent AndroidxCoreView AndroidxCoreGraphics AndroidxCoreWidget AndroidxCoreOs AndroidxAppcompatApp AndroidxAppcompatWidget AndroidxActivity AndroidxActivityResult AndroidxActivityResultContract AndroidxFragmentApp AndroidxLifecycle AndroidxRecyclerviewWidget AndroidxConstraintlayoutWidget AndroidxViewpager2Widget AndroidxViewpager2Adapter AndroidxWebkit AndroidxWork AndroidxBiometric AndroidxBrowserCustomtabs AndroidxBrowserTrusted AndroidxDocumentfileProvider AndroidxExifinterfaceMedia AndroidxPreference AndroidxSecurityCrypto AndroidxSwiperefreshlayoutWidget ComGoogleAndroidMaterialButton ComGoogleAndroidMaterialSnackbar ComGoogleAndroidMaterialTextfield ComGoogleAndroidMaterialFloatingactionbutton ComGoogleAndroidMaterialAppbar ComGoogleAndroidMaterialCard ComGoogleAndroidMaterialBottomnavigation ComGoogleAndroidMaterialNavigation ComGoogleAndroidMaterialTabs"
fi

LIST="$JNI_ROOT/out/androidx-jars.txt"
androidx_jar_list > "$LIST"
cd "$JNI_ROOT"
# Start the requested packages clean (classes can disappear between
# artifact versions); the run stamp is shared with the platform run.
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
