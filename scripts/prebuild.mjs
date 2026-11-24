#!/usr/bin/env node
/**
 * jni prebuild (moon.mod: --moonbit-unstable-prebuild).
 *
 * Link flags must not live in moon.pkg (F7: that links a library as an
 * executable). This script emits them for packages in this module only.
 *
 * JNI_TARGET=android adds -Wl,--gc-sections -llog -landroid to <mod>/JniRuntime,
 * which moon then propagates to every executable and test that imports it.
 * The host default emits only -lz for <mod>/JniTools, so `moon test` does not
 * look for liblog.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

function emit(obj) {
  process.stdout.write(`${JSON.stringify(obj)}\n`);
}

function moduleName(modPath) {
  try {
    const text = fs.readFileSync(modPath, "utf8");
    const m = text.match(/^\s*name\s*=\s*"([^"]+)"/m);
    if (m) return m[1];
  } catch {
    // ignore missing or unreadable moon.mod
  }
  return "opraying/jni";
}

function resolveRoot() {
  // Always anchor on this script's module root (never process.cwd() or MOON_MOD="moon.mod")
  // so external consumers depending on `opraying/jni` resolve this repo's JniTools/moon.mod.
  const byScript = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
  if (fs.existsSync(path.join(byScript, "moon.mod"))) {
    return byScript;
  }
  const moonMod = process.env.MOON_MOD;
  if (moonMod) {
    const byEnv = path.dirname(path.resolve(moonMod));
    if (fs.existsSync(path.join(byEnv, "moon.mod"))) {
      return byEnv;
    }
  }
  return byScript;
}

function main() {
  const mbtTarget = (process.env.MBT_TARGET || "").trim().toLowerCase();
  let target;
  if (mbtTarget) {
    if (!mbtTarget.startsWith("android")) {
      emit({ vars: { JNI_TARGET: "inactive" }, link_configs: [] });
      return;
    }
    target = "android";
  } else {
    target = (process.env.JNI_TARGET || "host").trim().toLowerCase() || "host";
  }

  const backend = process.env.MOON_BACKEND || "native";
  if (backend !== "native" && backend !== "llvm") {
    emit({ vars: { JNI_TARGET: target }, link_configs: [] });
    return;
  }

  const root = resolveRoot();
  const mod = moduleName(path.join(root, "moon.mod"));
  const configs = [];
  if (!mbtTarget && fs.existsSync(path.join(root, "JniTools"))) {
    configs.push({ package: `${mod}/JniTools`, link_flags: "-lz" });
  }
  if (target === "android") {
    configs.push({
      package: `${mod}/JniRuntime`,
      link_flags: "-Wl,--gc-sections -llog -landroid",
    });
  }
  emit({ vars: { JNI_TARGET: target }, link_configs: configs });
}

main();
