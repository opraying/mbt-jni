#!/usr/bin/env python3
"""Attribute the bytes of an unstripped Android .so to MoonBit packages.

    so-size.py LIB.so [LIB.so ...]

Uses llvm-nm (from $ANDROID_NDK_PREBUILT) on the symbol table: MoonBit
symbols are mangled as _M0<kind>P<n><len><seg>... (the package path), C
symbols are grouped as JniRuntime C (jni_*), MoonBit runtime (moonbit_*),
and other C. Sizes are the symbols' st_size (code + data), so the total is
below the file size (headers, dynsym, unwind tables). Linker GC has already
dropped what nothing references, so a package's row is what this app pulls
in, not the package's full size.
"""
import collections, os, re, subprocess, sys

NM = os.path.join(os.environ.get("ANDROID_NDK_PREBUILT", ""), "bin", "llvm-nm")


def package_of(sym):
    if sym.startswith("_M0"):
        i = 3
        while i < len(sym) and sym[i].isupper() and sym[i] != "P":
            i += 1
        if i < len(sym) and sym[i] == "P":
            i += 1
            if i < len(sym) and sym[i].isupper():
                # PC / PB ...: a moonbitlang/core package.
                return "moonbitlang/core"
            m = re.match(r"\d", sym[i:])
            if m:
                count = int(sym[i])
                i += 1
                segs = []
                for _ in range(count):
                    m = re.match(r"(\d+)", sym[i:])
                    if not m:
                        break
                    n = int(m.group(1))
                    i += len(m.group(1))
                    segs.append(sym[i:i + n])
                    i += n
                if count > 0 and len(segs) == count:
                    path = "/".join(segs).replace("__", "_")
                    if path.startswith("moonbitlang/core"):
                        return "moonbitlang/core"
                    return path.replace("opraying/jni/", "")
        return "moonbit (other)"
    if sym.startswith("jni_") or sym.startswith("Java_") or sym == "JNI_OnLoad":
        return "JniRuntime C"
    if sym.startswith("moonbit_") or sym.startswith("Moonbit"):
        return "moonbit runtime C"
    return "other C"


def main():
    for so in sys.argv[1:]:
        out = subprocess.run([NM, "-S", "--size-sort", "--defined-only", so],
                             capture_output=True, text=True, check=True).stdout
        sizes = collections.Counter()
        for line in out.splitlines():
            parts = line.split()
            if len(parts) < 4 or parts[2] in "UuvVwW":
                continue
            sizes[package_of(parts[3])] += int(parts[1], 16)
        total = sum(sizes.values())
        print("%s: %d bytes file, %d bytes in sized symbols" % (os.path.basename(so), os.path.getsize(so), total))
        for pkg, n in sizes.most_common():
            print("  %-34s %9d  %5.1f%%" % (pkg, n, 100.0 * n / max(total, 1)))


if __name__ == "__main__":
    main()