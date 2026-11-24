#!/usr/bin/env python3
"""jni prebuild (moon.mod: --moonbit-unstable-prebuild).

Link flags must not live in moon.pkg (F7: that links a library as an
executable). This script emits them for packages in this module only.

JNI_TARGET=android adds -Wl,--gc-sections -llog -landroid to <mod>/JniRuntime, which moon then
propagates to every executable and test that imports it. The host default emits
only -lz for <mod>/JniTools, so `moon test` does not look for liblog.
"""
import json
import os
import re
import sys


def emit(obj):
    sys.stdout.write(json.dumps(obj))
    sys.stdout.write("\n")


def module_name(mod_path):
    try:
        with open(mod_path) as f:
            for line in f:
                m = re.match(r'\s*name\s*=\s*"([^"]+)"', line)
                if m:
                    return m.group(1)
    except OSError:
        pass
    return "opraying/jni"


def main():
    mbt_target = os.environ.get("MBT_TARGET", "").strip().lower()
    if mbt_target:
        if not mbt_target.startswith("android"):
            emit({"vars": {"JNI_TARGET": "inactive"}, "link_configs": []})
            return
        target = "android"
    else:
        target = os.environ.get("JNI_TARGET", "host").strip().lower() or "host"
    if os.environ.get("MOON_BACKEND", "native") not in ("native", "llvm"):
        emit({"vars": {"JNI_TARGET": target}})
        return
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if not os.path.isfile(os.path.join(root, "moon.mod")):
        moon_mod = os.environ.get("MOON_MOD")
        if moon_mod:
            root = os.path.dirname(os.path.abspath(moon_mod))
    mod = module_name(os.path.join(root, "moon.mod"))
    configs = []
    if not mbt_target and os.path.isdir(os.path.join(root, "JniTools")):
        configs.append({"package": f"{mod}/JniTools", "link_flags": "-lz"})
    if target == "android":
        configs.append(
            {
                "package": f"{mod}/JniRuntime",
                "link_flags": "-Wl,--gc-sections -llog -landroid",
            }
        )
    emit({"vars": {"JNI_TARGET": target}, "link_configs": configs})


if __name__ == "__main__":
    main()
