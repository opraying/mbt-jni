#!/bin/sh
# Repo-internal helper (CheckJNI / AndroidX test harness): dex + pack one already-built .so. No Kotlin.
# For end-user Android applications, prefer `mx pack -t android-arm64|android-universal -f apk` (`opraying/xtool`).
# Usage: pack-apk.sh MANIFEST SO_FILE LIB_BASENAME OUT_APK [extra.java ...]
set -eu

if [ "$#" -lt 4 ]; then
  echo "usage: pack-apk.sh MANIFEST SO_FILE LIB_BASENAME OUT_APK [extra.java ...]" >&2
  exit 1
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$SCRIPT_DIR/env.sh"

MANIFEST=$1
SO_FILE=$2
LIB_BASE=$3
OUT_APK=$4
shift 4

if [ ! -f "$ANDROID_JAR" ]; then
  echo "pack-apk: android.jar not found at $ANDROID_JAR" >&2
  exit 1
fi
if [ ! -x "$ANDROID_BUILD_TOOLS/d8" ]; then
  echo "pack-apk: d8 not found at $ANDROID_BUILD_TOOLS" >&2
  exit 1
fi

HOST_DIR="$JNI_ROOT/out/host-classes"
mkdir -p "$HOST_DIR"
LIB_NAME=$(basename "$LIB_BASE" .so)
LIB_NAME=${LIB_NAME#lib}
# Subclass stubs ([subclass] in JniTools/translation-config.toml): one spec per
# class in generated/stubs, written as .class files by JniHostGen. androidx
# stubs only go into androidx APKs.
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
# Optional app-defined @jni_subclass stubs (space-separated .stub files or directories).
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
# Host tools must not inherit the Android cross compiler.
(
  cd "$JNI_ROOT"
  env -u MOON_CC -u MOON_AR -u JNI_TARGET \
    JNI_HOST_DIR="$HOST_DIR" JNI_LIB_NAME="$LIB_NAME" JNI_STUB_LOAD_LIB=1 JNI_STUBS="$STUBS" \
    moon run --target native JniHostGen
)

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jni-apk.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/classes" "$WORK/gen"

CLASSPATH_JARS="$ANDROID_JAR"
LINK_ARGS=""
R_JAVA=""
PACK_JETPACK=0
AX_OUT=""
if [ "${JNI_PACK_WEAROS:-0}" = 1 ]; then
  # Wear OS Jetpack (+ AndroidX transitive): classes, resources, manifest merge.
  # shellcheck disable=SC1091
  . "$SCRIPT_DIR/wearos-env.sh"
  AX_LIST="$JNI_ROOT/out/wearos-jars.txt"
  AX_OUT="$JNI_ROOT/out/wearos-bundle"
  mkdir -p "$JNI_ROOT/out"
  wearos_jar_list > "$AX_LIST"
  PACK_JETPACK=1
elif [ "${JNI_PACK_ANDROIDX:-0}" = 1 ]; then
  # androidx: classes (dexed once, cached in out/androidx-bundle), aar
  # resources, and the libraries' manifest entries. See BUILD.md.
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
  # Later -R overlays win: pass the list in reverse so direct deps win.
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

# shellcheck disable=SC2086
"$ANDROID_BUILD_TOOLS/aapt2" link -o "$WORK/unsigned.apk" \
  --manifest "$MANIFEST" \
  -I "$ANDROID_JAR" \
  --min-sdk-version "$ANDROID_MIN_API" --target-sdk-version "$ANDROID_API" $LINK_ARGS
R_JAVA=$(find "$WORK/gen" -name '*.java' | sort)

RUNTIME_JAVA=$(find "$JNI_ROOT/JniRuntime/java" -name '*.java' | sort)
# androidx/wearos: the R classes are compiled and dexed apart (cached below).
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
  # R classes: one per androidx package (~10 MB of class files). They depend
  # only on the resources and the manifest package, so they are compiled and
  # dexed once per distinct set of R sources (out/androidx-bundle/rdex/KEY).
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
  # The app's own classes, then the R dex files, then the androidx dex files.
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
  (cd "$AX_OUT/javares" && zip -q -r "$WORK/unsigned.apk" META-INF)
else
  # shellcheck disable=SC2046
  "$ANDROID_BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api "$ANDROID_MIN_API" \
    --output "$WORK" $(find "$WORK/classes" -name '*.class')
fi
(
  cd "$WORK"
  zip -q -j unsigned.apk classes*.dex
  if [ -n "${JNI_PACK_LIBS:-}" ]; then
    for item in $JNI_PACK_LIBS; do
      abi=${item%%:*}
      so=${item#*:}
      mkdir -p "lib/$abi"
      cp "$so" "lib/$abi/$LIB_BASE"
      zip -q -0 unsigned.apk "lib/$abi/$LIB_BASE"
    done
  else
    mkdir -p "lib/arm64-v8a"
    cp "$SO_FILE" "lib/arm64-v8a/$LIB_BASE"
    zip -q -0 unsigned.apk "lib/arm64-v8a/$LIB_BASE"
  fi
)
"$ANDROID_BUILD_TOOLS/zipalign" -f -P 16 4 "$WORK/unsigned.apk" "$WORK/aligned.apk"
KS="$JNI_ROOT/debug.keystore"
if [ ! -f "$KS" ]; then
  "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$KS" -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=jni"
fi
mkdir -p "$(dirname "$OUT_APK")"
"$ANDROID_BUILD_TOOLS/apksigner" sign --ks "$KS" --ks-pass pass:android \
  --key-pass pass:android --out "$OUT_APK" "$WORK/aligned.apk"
PROGUARD_OUT="${JNI_PROGUARD_OUT:-$OUT_APK.proguard.pro}"
mkdir -p "$(dirname "$PROGUARD_OUT")"
cat > "$PROGUARD_OUT" <<'PROGUARD'
# Auto-generated ProGuard / R8 keep rules for opraying/jni
-keep class mbt.runtime.** { *; }
-keep class mbt.sub.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
PROGUARD
echo "apk: $OUT_APK"