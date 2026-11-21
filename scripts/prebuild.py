#!/usr/bin/env python3
"""jni prebuild (moon.mod: --moonbit-unstable-prebuild).

Link flags must not live in moon.pkg (F7: that links a library as an
executable). This script emits them for packages in this module only.

JNI_TARGET=android adds -llog to jni/JniRuntime, which moon then propagates
to every executable and test that imports it. The host default emits nothing,
so `moon test` does not look for liblog.
"""
import json
import os
import sys


def emit(obj):
    sys.stdout.write(json.dumps(obj))
    sys.stdout.write("\n")


def main():
    target = os.environ.get("JNI_TARGET", "host").strip().lower() or "host"
    if os.environ.get("MOON_BACKEND", "native") not in ("native", "llvm"):
        emit({"vars": {"JNI_TARGET": target}})
        return
    configs = []
    configs.append({"package": "jni/JniTools", "link_flags": "-lz"})
    if target == "android":
        configs.append(
            {"package": "jni/JniRuntime", "link_flags": "-llog -landroid"}
        )
    emit({"vars": {"JNI_TARGET": target}, "link_configs": configs})


if __name__ == "__main__":
    main()
