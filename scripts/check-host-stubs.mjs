#!/usr/bin/env node
// Verify that every `extern "C" fn ... = "<sym>"` declared in `JniRuntime/*.mbt`
// has a defined symbol in the host-compiled `libJniRuntime.a` archive.
// Prevents Android-only `#ifdef __ANDROID__` C functions from missing their
// non-Android `#else` host stubs and breaking downstream host tests at link time.
//
// Usage:
//   node scripts/check-host-stubs.mjs
//   node scripts/check-host-stubs.mjs --help

import { execFileSync } from "node:child_process"
import { existsSync, readdirSync, readFileSync } from "node:fs"
import { dirname, join, resolve } from "node:path"
import { fileURLToPath } from "node:url"

const argv = process.argv.slice(2)
if (argv.includes("-h") || argv.includes("--help")) {
  console.log(`Usage: node scripts/check-host-stubs.mjs

Verifies that every extern "C" symbol declared in JniRuntime/*.mbt is defined
in the host-compiled libJniRuntime.a archive (catching missing !__ANDROID__
host stubs before downstream host tests fail to link).`)
  process.exit(0)
}

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const candidates = [
  join(repoRoot, "_build/native/debug/test/JniRuntime/libJniRuntime.a"),
  join(repoRoot, "_build/native/debug/build/JniRuntime/libJniRuntime.a"),
]
const archive = candidates.find((p) => existsSync(p))
if (!archive) {
  console.error(
    `check-host-stubs: libJniRuntime.a not found (run './scripts/jni-build.sh test' first). Checked:\n  ${candidates.join("\n  ")}`,
  )
  process.exit(1)
}

const nmOut = execFileSync("nm", ["-g", "--defined-only", archive], {
  encoding: "utf8",
  maxBuffer: 16 * 1024 * 1024,
})
const defined = new Set()
for (const line of nmOut.split("\n")) {
  const parts = line.trim().split(/\s+/)
  if (parts.length >= 3) {
    // Strip leading underscore on macOS Mach-O symbols
    defined.add(parts[parts.length - 1].replace(/^_/, ""))
  }
}

const jniRuntimeDir = join(repoRoot, "JniRuntime")
const externs = new Map()
for (const name of readdirSync(jniRuntimeDir).sort()) {
  if (!name.endsWith(".mbt")) continue
  const full = join(jniRuntimeDir, name)
  const cleaned = readFileSync(full, "utf8")
    .split("\n")
    .map((l) => (l.trimStart().startsWith("//") ? "" : l))
    .join("\n")
  const re = /extern\s+"C"\s+fn\s+[\s\S]*?=\s*"([A-Za-z0-9_]+)"/g
  let m
  while ((m = re.exec(cleaned)) !== null) {
    const sym = m[1]
    if (!externs.has(sym)) externs.set(sym, name)
  }
}

const missing = []
for (const [sym, file] of externs.entries()) {
  if (!defined.has(sym)) {
    missing.push({ sym, file })
  }
}

if (missing.length > 0) {
  console.error(
    `check-host-stubs: FAIL — ${missing.length} extern "C" symbol(s) missing from host ${archive}:`,
  )
  for (const { sym, file } of missing) {
    console.error(`  - ${sym} (declared in JniRuntime/${file})`)
  }
  process.exit(1)
}

console.log(
  `check-host-stubs: ok (${externs.size} extern "C" symbols verified in libJniRuntime.a)`,
)
