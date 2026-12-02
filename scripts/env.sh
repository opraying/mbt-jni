# Source from every jni script. Set JNI_ANDROID_ENV to a script that
# exports the Android SDK, NDK, JDK, and adb. Do not hard-code them here.
# shellcheck shell=sh

# Sourced from bash, BASH_SOURCE is this file. From sh, $0 is the caller
# (scripts/*.sh or android-cc/cc, one directory deeper).
if [ -n "${BASH_SOURCE:-}" ]; then
  _self=${BASH_SOURCE[0]}
else
  _self=$0
fi
_caller_dir=$(CDPATH= cd -- "$(dirname "$_self")" && pwd)
if [ -f "$_caller_dir/env.sh" ]; then
  _JNI_ENV_DIR=$_caller_dir
elif [ -f "$_caller_dir/../env.sh" ]; then
  _JNI_ENV_DIR=$(CDPATH= cd -- "$_caller_dir/.." && pwd)
else
  echo "jni-env: cannot locate env.sh from $_self" >&2
  return 1 2>/dev/null || exit 1
fi
JNI_ROOT=$(CDPATH= cd -- "$_JNI_ENV_DIR/.." && pwd)

if [ -z "${JNI_ANDROID_ENV:-}" ] || [ ! -f "$JNI_ANDROID_ENV" ]; then
  echo "jni-env: set JNI_ANDROID_ENV to the Android SDK env script" >&2
  return 1 2>/dev/null || exit 1
fi
# shellcheck disable=SC1090
. "$JNI_ANDROID_ENV"

if [ -z "${MOON_TOOLCHAIN_ROOT:-}" ]; then
  _moon_bin=$(command -v moon 2>/dev/null || true)
  if [ -n "$_moon_bin" ] && [ -f "$_moon_bin" ]; then
    MOON_TOOLCHAIN_ROOT=$(sed -n "s/^export MOON_TOOLCHAIN_ROOT='\\(.*\\)'/\\1/p" "$_moon_bin" | head -n 1)
  fi
fi
if [ -z "${MOON_TOOLCHAIN_ROOT:-}" ] || [ ! -x "$MOON_TOOLCHAIN_ROOT/bin/moon" ]; then
  echo "jni-env: moon not on PATH and MOON_TOOLCHAIN_ROOT is unset" >&2
  return 1 2>/dev/null || exit 1
fi
export MOON_TOOLCHAIN_ROOT
export PATH="$MOON_TOOLCHAIN_ROOT/bin:$PATH"

if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  ANDROID_NDK_HOME=$(ls -d "$ANDROID_HOME"/ndk/* 2>/dev/null | sort | tail -n 1)
fi
if [ -z "${ANDROID_NDK_HOME:-}" ] || [ ! -d "$ANDROID_NDK_HOME" ]; then
  echo "jni-env: no NDK under \$ANDROID_HOME/ndk (set ANDROID_NDK_HOME)" >&2
  return 1 2>/dev/null || exit 1
fi
export ANDROID_NDK_HOME

ANDROID_API="${ANDROID_API:-35}"
export ANDROID_API
# The APK minSdkVersion: manifests, aapt2 --min-sdk-version, d8 --min-api,
# and the NDK API level native code is compiled for (the clang triple). A .so
# built for a newer level than the device's can fail dlopen on missing libc
# symbols, so native code must not target ANDROID_API (the compile SDK).
ANDROID_MIN_API="${ANDROID_MIN_API:-26}"
export ANDROID_MIN_API

_prebuilt=$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/* 2>/dev/null | head -n 1)
if [ -z "$_prebuilt" ]; then
  echo "jni-env: NDK llvm prebuilt not found" >&2
  return 1 2>/dev/null || exit 1
fi
export ANDROID_NDK_PREBUILT="$_prebuilt"
export ANDROID_CC="$ANDROID_NDK_PREBUILT/bin/aarch64-linux-android${ANDROID_MIN_API}-clang"
export ANDROID_AR="$ANDROID_NDK_PREBUILT/bin/llvm-ar"
if [ ! -x "$ANDROID_CC" ] || [ ! -x "$ANDROID_AR" ]; then
  echo "jni-env: missing $ANDROID_CC or $ANDROID_AR" >&2
  return 1 2>/dev/null || exit 1
fi

# d8 rejects newer JDKs. Prefer an explicit JAVA_HOME, else Homebrew / Linux / PATH javac.
if [ -z "${JAVA_HOME:-}" ]; then
  if [ -x /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home/bin/java ]; then
    JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
  elif [ -x /usr/lib/jvm/java-17-openjdk/bin/java ]; then
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk
  else
    _javac=$(command -v javac 2>/dev/null || true)
    if [ -n "$_javac" ] && [ -x "$_javac" ]; then
      JAVA_HOME=$(python3 -c 'import os,sys; print(os.path.dirname(os.path.dirname(os.path.realpath(sys.argv[1]))))' "$_javac" 2>/dev/null || true)
    fi
    unset _javac
  fi
fi
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "$JAVA_HOME/bin/java" ]; then
  echo "jni-env: JDK 17 not found (set JAVA_HOME)" >&2
  return 1 2>/dev/null || exit 1
fi
export JAVA_HOME
export PATH="$JAVA_HOME/bin:$PATH"

if [ -z "${KOTLIN_HOME:-}" ] && [ -d /opt/homebrew/opt/kotlin/libexec ]; then
  KOTLIN_HOME=/opt/homebrew/opt/kotlin/libexec
fi
if [ -n "${KOTLIN_HOME:-}" ]; then
  export KOTLIN_HOME
fi

ANDROID_BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-$ANDROID_HOME/build-tools/${ANDROID_API}.0.0}"
export ANDROID_BUILD_TOOLS
ANDROID_JAR="${ANDROID_JAR:-$ANDROID_HOME/platforms/android-${ANDROID_API}/android.jar}"
export ANDROID_JAR

export MOONBIT_NEW_NATIVE="${MOONBIT_NEW_NATIVE:-0}"

# moon hashes the compiler argv, not the triple the cc wrapper picks from
# ANDROID_MIN_API: start an Android --target-dir over when it was built for
# another API level, so no object compiled for a newer libc is linked.
jni_android_target_dir() {
  if [ "$(cat "$1/.ndk-api" 2>/dev/null)" != "$ANDROID_MIN_API" ]; then
    rm -rf "$1"
    mkdir -p "$1"
    echo "$ANDROID_MIN_API" > "$1/.ndk-api"
  fi
}
unset _JNI_ENV_DIR _moon_bin _prebuilt
