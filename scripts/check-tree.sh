#!/usr/bin/env bash
# Integrity check for generated symlinks and hand-written moon.pkg imports
# (mbt-win32/scripts/check-tree.sh analogue).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 - <<'PY'
import glob, os, re, sys

errors = 0

# 1. Verify every <Pkg>/*.generated.mbt symlink resolves to an existing file under generated/
symlinks = sorted(glob.glob("*/*.generated.mbt"))
broken = 0
for link in symlinks:
    if not os.path.islink(link):
        continue
    raw = os.readlink(link)
    target = os.path.normpath(os.path.join(os.path.dirname(link), raw))
    if not target.startswith("generated" + os.sep):
        print(f"BAD SYMLINK TARGET (outside generated/): {link} -> {target}")
        broken += 1
        errors += 1
    elif not os.path.isfile(target):
        print(f"BROKEN SYMLINK: {link} -> {target}")
        broken += 1
        errors += 1

print(f"symlink check: {len(symlinks)} generated symlinks, {broken} broken")

# 2. Verify every @Pkg. reference in hand-written *.mbt (excluding *.generated.mbt,
#    *_test.mbt, *_wbtest.mbt) has a matching moon.pkg import.
import_errors = []
BUILTIN = {"moonbitlang", "builtin"}
pkgfiles = sorted(glob.glob("*/moon.pkg") + glob.glob("examples/*/moon.pkg"))
for pkgfile in pkgfiles:
    pkg = os.path.dirname(pkgfile)
    src = open(pkgfile, encoding="utf-8").read()
    aliases = set()
    for m in re.finditer(r'"([^"]+)"(?:\s+as\s+@?([A-Za-z0-9_]+)|\s*@\s*([A-Za-z0-9_]+))?', src):
        path = m.group(1)
        alias = m.group(2) or m.group(3)
        if "/" in path:
            aliases.add(alias or path.rsplit("/", 1)[1])
    for f in sorted(glob.glob(f"{pkg}/*.mbt")):
        if (
            f.endswith(".generated.mbt")
            or f.endswith("_test.mbt")
            or f.endswith("_wbtest.mbt")
        ):
            continue
        refs = set()
        for line in open(f, encoding="utf-8"):
            s = line.strip()
            if s.startswith("//"):
                continue
            s = re.sub(r'"(?:\\.|[^"\\])*"', '""', s)
            refs.update(re.findall(r'@([A-Za-z_][A-Za-z0-9_]*)\.', s))
        missing = sorted(r for r in refs - aliases if r not in BUILTIN)
        if missing:
            import_errors.append((f, missing))

print(f"import check: {len(pkgfiles)} packages, {len(import_errors)} files missing moon.pkg imports")
for f, missing in import_errors[:30]:
    print(f"  MISSING IMPORT: {f}: {missing}")
if import_errors:
    errors += len(import_errors)

sys.exit(1 if errors else 0)
PY
