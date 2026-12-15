#!/bin/sh
# Repo-internal helper (CheckJNI / AndroidX test harness): dex + pack one already-built .so into an .aab.
# For end-user Android applications, prefer `mx pack -t android-arm64|android-universal -f aab` (`opraying/xtool`).
# Usage: pack-aab.sh MANIFEST SO_FILE LIB_BASENAME OUT_AAB [extra.java ...]
set -eu

if [ "$#" -lt 4 ]; then
  echo "usage: pack-aab.sh MANIFEST SO_FILE LIB_BASENAME OUT_AAB [extra.java ...]" >&2
  exit 1
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

MANIFEST=$1
SO_FILE=$2
LIB_BASE=$3
OUT_AAB=$4
shift 4

if [ ! -f "$ANDROID_JAR" ]; then
  echo "pack-aab: android.jar not found at $ANDROID_JAR" >&2
  exit 1
fi
if [ ! -x "$ANDROID_BUILD_TOOLS/d8" ]; then
  echo "pack-aab: d8 not found at $ANDROID_BUILD_TOOLS" >&2
  exit 1
fi
if [ ! -x "$JAVA_HOME/bin/jarsigner" ]; then
  echo "pack-aab: jarsigner not found at $JAVA_HOME/bin/jarsigner" >&2
  exit 1
fi

HOST_DIR="$JNI_ROOT/out/host-classes"
mkdir -p "$HOST_DIR"
LIB_NAME=$(basename "$LIB_BASE" .so)
LIB_NAME=${LIB_NAME#lib}

STUB_DIR="$HOST_DIR/stubs"
rm -rf "$STUB_DIR"
mkdir -p "$STUB_DIR"
STUBS=""
for spec in "$JNI_ROOT"/generated/stubs/*.stub; do
  [ -f "$spec" ] || continue
  case $(basename "$spec") in
    AndroidxWear*) [ "${JNI_PACK_WEAROS:-0}" = 1 ] || continue ;;
    Androidx* | ComGoogle*)
      [ "${JNI_PACK_ANDROIDX:-0}" = 1 ] || [ "${JNI_PACK_WEAROS:-0}" = 1 ] || continue ;;
  esac
  STUBS="$STUBS $spec"
done
if [ -n "${JNI_EXTRA_STUBS:-}" ]; then
  for item in $JNI_EXTRA_STUBS; do
    if [ -d "$item" ]; then
      for spec in "$item"/*.stub; do
        [ -f "$spec" ] && STUBS="$STUBS $spec"
      done
    elif [ -f "$item" ]; then
      STUBS="$STUBS $item"
    fi
  done
fi

(
  cd "$JNI_ROOT"
  env -u MOON_CC -u MOON_AR -u JNI_TARGET \
    JNI_HOST_DIR="$HOST_DIR" JNI_LIB_NAME="$LIB_NAME" JNI_STUB_LOAD_LIB=1 JNI_STUBS="$STUBS" \
    moon run --target native JniHostGen
)

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jni-aab.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/classes" "$WORK/gen"

CLASSPATH_JARS="$ANDROID_JAR"
LINK_ARGS=""
PACK_JETPACK=0
AX_OUT=""
if [ "${JNI_PACK_WEAROS:-0}" = 1 ]; then
  # shellcheck disable=SC1091
  . "$SCRIPT_DIR/wearos-env.sh"
  AX_LIST="$JNI_ROOT/out/wearos-jars.txt"
  AX_OUT="$JNI_ROOT/out/wearos-bundle"
  mkdir -p "$JNI_ROOT/out"
  wearos_jar_list > "$AX_LIST"
  PACK_JETPACK=1
elif [ "${JNI_PACK_ANDROIDX:-0}" = 1 ]; then
  # shellcheck disable=SC1091
  . "$SCRIPT_DIR/androidx-env.sh"
  AX_LIST="$JNI_ROOT/out/androidx-jars.txt"
  AX_OUT="$JNI_ROOT/out/androidx-bundle"
  mkdir -p "$JNI_ROOT/out"
  androidx_jar_list > "$AX_LIST"
  PACK_JETPACK=1
fi
if [ "$PACK_JETPACK" = 1 ]; then
  python3 "$SCRIPT_DIR/androidx_bundle.py" "$AX_LIST" "$AX_OUT" \
    "$ANDROID_BUILD_TOOLS/aapt2" "$ANDROID_BUILD_TOOLS/d8" "$ANDROID_JAR" "$ANDROID_MIN_API"
  python3 "$SCRIPT_DIR/androidx_manifest.py" "$MANIFEST" "$AX_OUT/manifest.xml" \
    "$WORK/AndroidManifest.xml"
  MANIFEST="$WORK/AndroidManifest.xml"
  CLASSPATH_JARS="$ANDROID_JAR:$AX_OUT/classes.jar"
  for z in $(ls "$AX_OUT"/res/*.zip | sort -r); do
    LINK_ARGS="$LINK_ARGS -R $z"
  done
  LINK_ARGS="$LINK_ARGS --auto-add-overlay --java $WORK/gen"
  LINK_ARGS="$LINK_ARGS --extra-packages $(paste -sd: "$AX_OUT/packages.txt")"
fi

if [ -n "${JNI_APP_RES_DIR:-}" ] && [ -d "$JNI_APP_RES_DIR" ]; then
  "$ANDROID_BUILD_TOOLS/aapt2" compile --dir "$JNI_APP_RES_DIR" -o "$WORK/app-res.zip"
  LINK_ARGS="$LINK_ARGS -R $WORK/app-res.zip"
  if [ "$PACK_JETPACK" != 1 ]; then
    LINK_ARGS="$LINK_ARGS --auto-add-overlay --java $WORK/gen"
  fi
fi
if [ -n "${JNI_APP_ASSETS_DIR:-}" ] && [ -d "$JNI_APP_ASSETS_DIR" ]; then
  LINK_ARGS="$LINK_ARGS -A $JNI_APP_ASSETS_DIR -0 .jsbundle -0 .hbc -0 .pak"
fi

# Link resources + manifest in proto format for App Bundle (base module).
# shellcheck disable=SC2086
"$ANDROID_BUILD_TOOLS/aapt2" link --proto-format -o "$WORK/proto-base.apk" \
  --manifest "$MANIFEST" \
  -I "$ANDROID_JAR" \
  --min-sdk-version "$ANDROID_MIN_API" --target-sdk-version "$ANDROID_API" $LINK_ARGS
R_JAVA=$(find "$WORK/gen" -name '*.java' | sort)

RUNTIME_JAVA=$(find "$JNI_ROOT/JniRuntime/java" -name '*.java' | sort)
APP_R=$R_JAVA
if [ "$PACK_JETPACK" = 1 ]; then
  APP_R=""
fi
# shellcheck disable=SC2086
"$JAVA_HOME/bin/javac" --release 17 -classpath "$CLASSPATH_JARS" -nowarn \
  -d "$WORK/classes" $RUNTIME_JAVA "$@" $APP_R
cp "$HOST_DIR"/*.class "$WORK/classes/"
if [ -n "$STUBS" ]; then
  cp "$STUB_DIR"/*.class "$WORK/classes/"
fi

if [ "$PACK_JETPACK" = 1 ]; then
  R_KEY=$(cat $R_JAVA | shasum | cut -c1-16)
  R_DEX="$AX_OUT/rdex/$R_KEY"
  if [ ! -f "$R_DEX/stamp" ]; then
    rm -rf "$AX_OUT/rdex" "$WORK/rclasses"
    mkdir -p "$R_DEX" "$WORK/rclasses"
    # shellcheck disable=SC2086
    "$JAVA_HOME/bin/javac" --release 17 -nowarn -d "$WORK/rclasses" $R_JAVA
    # shellcheck disable=SC2046
    "$ANDROID_BUILD_TOOLS/d8" --release --lib "$ANDROID_JAR" --min-api "$ANDROID_MIN_API" \
      --output "$R_DEX" $(find "$WORK/rclasses" -name '*.class')
    touch "$R_DEX/stamp"
  fi
  mkdir -p "$WORK/appdex"
  # shellcheck disable=SC2046
  "$ANDROID_BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --classpath "$AX_OUT/classes.jar" \
    --min-api "$ANDROID_MIN_API" --output "$WORK/appdex" $(find "$WORK/classes" -name '*.class')
  n=1
  for dex in $(ls "$WORK"/appdex/classes*.dex | sort -V) $(ls "$R_DEX"/classes*.dex | sort -V) \
    $(ls "$AX_OUT"/dex/classes*.dex | sort -V); do
    if [ "$n" -eq 1 ]; then
      cp "$dex" "$WORK/classes.dex"
    else
      cp "$dex" "$WORK/classes$n.dex"
    fi
    n=$((n + 1))
  done
else
  # shellcheck disable=SC2046
  "$ANDROID_BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api "$ANDROID_MIN_API" \
    --output "$WORK" $(find "$WORK/classes" -name '*.class')
fi

LIBS_SPEC="${JNI_PACK_LIBS:-arm64-v8a:$SO_FILE}"
JAVARES_DIR=""
if [ "$PACK_JETPACK" = 1 ] && [ -d "$AX_OUT/javares" ]; then
  JAVARES_DIR="$AX_OUT/javares"
fi

python3 - "$WORK/proto-base.apk" "$WORK" "$LIB_BASE" "$LIBS_SPEC" "$JAVARES_DIR" "$WORK/unsigned.aab" <<'PY'
import glob
import os
import sys
import zipfile

proto_apk, work_dir, lib_base, libs_spec, javares_dir, out_aab = sys.argv[1:7]
UNCOMPRESSED_EXTS = (".jsbundle", ".hbc", ".pak")

with zipfile.ZipFile(proto_apk, "r") as zin, zipfile.ZipFile(out_aab, "w") as zout:
    for info in zin.infolist():
        name = info.filename
        data = zin.read(name)
        if name == "AndroidManifest.xml":
            target = "base/manifest/AndroidManifest.xml"
            comp = zipfile.ZIP_DEFLATED
        elif name == "resources.pb":
            target = "base/resources.pb"
            comp = zipfile.ZIP_DEFLATED
        elif name.startswith("res/"):
            target = "base/" + name
            comp = info.compress_type
        elif name.startswith("assets/"):
            target = "base/" + name
            comp = zipfile.ZIP_STORED if name.endswith(UNCOMPRESSED_EXTS) else info.compress_type
        else:
            target = "base/root/" + name
            comp = info.compress_type
        zi = zipfile.ZipInfo(target)
        zi.compress_type = comp
        zout.writestr(zi, data)

    dex_files = sorted(glob.glob(os.path.join(work_dir, "classes*.dex")))
    for dex in dex_files:
        zi = zipfile.ZipInfo("base/dex/" + os.path.basename(dex))
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(dex, "rb") as fh:
            zout.writestr(zi, fh.read())

    for item in libs_spec.split():
        abi, _, so_path = item.partition(":")
        if not abi or not so_path:
            continue
        zi = zipfile.ZipInfo("base/lib/%s/%s" % (abi, lib_base))
        zi.compress_type = zipfile.ZIP_DEFLATED
        with open(so_path, "rb") as fh:
            zout.writestr(zi, fh.read())

    if javares_dir and os.path.isdir(javares_dir):
        for root, _, files in os.walk(javares_dir):
            for f in sorted(files):
                full = os.path.join(root, f)
                rel = os.path.relpath(full, javares_dir).replace(os.sep, "/")
                upper = rel.upper()
                if upper in ("META-INF/MANIFEST.MF",) or upper.endswith((".SF", ".RSA", ".DSA", ".EC")):
                    continue
                zi = zipfile.ZipInfo("base/root/" + rel)
                zi.compress_type = zipfile.ZIP_DEFLATED
                with open(full, "rb") as fh:
                    zout.writestr(zi, fh.read())
PY

KS="${JNI_KEYSTORE:-$JNI_ROOT/debug.keystore}"
KS_PASS="${JNI_KEYSTORE_PASS:-android}"
KEY_ALIAS="${JNI_KEY_ALIAS:-androiddebugkey}"
KEY_PASS="${JNI_KEY_PASS:-android}"
if [ ! -f "$KS" ]; then
  "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$KS" -storepass "$KS_PASS" \
    -alias "$KEY_ALIAS" -keypass "$KEY_PASS" -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=jni"
fi

mkdir -p "$(dirname "$OUT_AAB")"
cp "$WORK/unsigned.aab" "$OUT_AAB"
"$JAVA_HOME/bin/jarsigner" -sigalg SHA256withRSA -digestalg SHA-256 \
  -keystore "$KS" -storepass "$KS_PASS" -keypass "$KEY_PASS" \
  "$OUT_AAB" "$KEY_ALIAS" >/dev/null

PROGUARD_OUT="${JNI_PROGUARD_OUT:-$OUT_AAB.proguard.pro}"
mkdir -p "$(dirname "$PROGUARD_OUT")"
cat > "$PROGUARD_OUT" <<'PROGUARD'
# Auto-generated ProGuard / R8 keep rules for opraying/jni
-keep class mbt.runtime.** { *; }
-keep class mbt.sub.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
PROGUARD
echo "aab: $OUT_AAB"
