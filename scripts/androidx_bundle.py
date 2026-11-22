#!/usr/bin/env python3
"""Prepare androidx artifacts for APK packing (used by pack-apk.sh).

  androidx_bundle.py LIST OUT_DIR AAPT2 D8 ANDROID_JAR

LIST holds one artifact path per line (scripts/androidx-env.sh order: direct
dependencies first; -sources.jar lines are ignored). Writes into OUT_DIR:

  classes.jar          every class, first artifact wins (duplicate KMP
                       coordinates in the transitive set ship older copies)
  dex/classes*.dex     classes.jar dexed once (d8 --release --min-api MIN_API)
  res/NN-name.zip      each aar's res/ compiled by aapt2 (NN = list order)
  packages.txt         the aars' manifest packages (for --extra-packages)
  manifest.xml         permissions + <application> children of every aar
  javares/             META-INF/services entries (coroutines' Main
                       dispatcher factory, ...)
  stamp                LIST contents + sizes/mtimes; reruns are skipped
"""
import io
import os
import shutil
import subprocess
import sys
import zipfile
import xml.etree.ElementTree as ET

ANDROID = "http://schemas.android.com/apk/res/android"
TOOLS = "http://schemas.android.com/tools"
ET.register_namespace("android", ANDROID)
ET.register_namespace("tools", TOOLS)


def artifacts(list_path):
    out = []
    with open(list_path, encoding="utf-8") as fh:
        for line in fh:
            item = line.strip()
            if not item or item.startswith("#") or item.endswith("-sources.jar"):
                continue
            if item.endswith(".aar") or item.endswith(".jar"):
                out.append(item)
    return out


def stamp_of(paths):
    rows = []
    for p in paths:
        st = os.stat(p)
        rows.append("%s %d %d" % (p, st.st_size, int(st.st_mtime)))
    return "\n".join(rows) + "\n"


def class_jars(path):
    """(name, ZipFile) for the class jars inside one artifact."""
    if path.endswith(".jar"):
        yield os.path.basename(path), zipfile.ZipFile(path)
        return
    aar = zipfile.ZipFile(path)
    names = aar.namelist()
    if "classes.jar" in names:
        yield "classes.jar", zipfile.ZipFile(io.BytesIO(aar.read("classes.jar")))
    for n in names:
        if n.startswith("libs/") and n.endswith(".jar"):
            yield n, zipfile.ZipFile(io.BytesIO(aar.read(n)))


def merge_manifest(out_root, tree, seen):
    """Copy permissions and <application> children; merge duplicates by name."""
    root = tree.getroot()
    app_out = out_root.find("application")
    name_key = "{%s}name" % ANDROID
    node_key = "{%s}node" % TOOLS
    for child in list(root):
        if child.tag in ("permission", "uses-permission"):
            key = (child.tag, child.get(name_key))
            if key not in seen:
                seen[key] = strip_tools(child)
                out_root.insert(0, seen[key])
    app = root.find("application")
    if app is None:
        return
    for child in list(app):
        if child.get(node_key) == "remove":
            continue
        key = ("app", child.tag, child.get(name_key))
        have = seen.get(key)
        if have is None:
            seen[key] = strip_tools(child)
            app_out.append(seen[key])
        else:
            names = {m.get(name_key) for m in have}
            for meta in child:
                if meta.get(node_key) != "remove" and meta.get(name_key) not in names:
                    have.append(strip_tools(meta))


def strip_tools(elem):
    for e in elem.iter():
        for k in [k for k in e.attrib if k.startswith("{%s}" % TOOLS)]:
            del e.attrib[k]
    return elem


def main():
    list_path, out_dir, aapt2, d8, android_jar = sys.argv[1:6]
    min_api = sys.argv[6] if len(sys.argv) > 6 else "33"
    paths = artifacts(list_path)
    stamp = stamp_of(paths) + "\nmin-api " + min_api
    stamp_path = os.path.join(out_dir, "stamp")
    if os.path.exists(stamp_path) and open(stamp_path, encoding="utf-8").read() == stamp:
        print("androidx-bundle: up to date (%s)" % out_dir)
        return
    shutil.rmtree(out_dir, ignore_errors=True)
    os.makedirs(os.path.join(out_dir, "res"))
    os.makedirs(os.path.join(out_dir, "dex"))
    javares = os.path.join(out_dir, "javares")
    os.makedirs(javares)

    seen_classes = set()
    packages = []
    man_root = ET.Element("manifest")
    ET.SubElement(man_root, "application")
    man_seen = {}
    dup = 0
    with zipfile.ZipFile(os.path.join(out_dir, "classes.jar"), "w", zipfile.ZIP_DEFLATED) as out:
        for k, path in enumerate(paths):
            for _, jar in class_jars(path):
                for info in jar.infolist():
                    n = info.filename
                    if n.startswith("META-INF/services/") and not n.endswith("/"):
                        dest = os.path.join(javares, n)
                        if not os.path.exists(dest):
                            os.makedirs(os.path.dirname(dest), exist_ok=True)
                            with open(dest, "wb") as fh:
                                fh.write(jar.read(n))
                        continue
                    if not n.endswith(".class") or n.startswith("META-INF/") or n == "module-info.class":
                        continue
                    if n in seen_classes:
                        dup += 1
                        continue
                    seen_classes.add(n)
                    out.writestr(info, jar.read(n))
            if not path.endswith(".aar"):
                continue
            aar = zipfile.ZipFile(path)
            names = aar.namelist()
            if "AndroidManifest.xml" in names:
                tree = ET.ElementTree(ET.fromstring(aar.read("AndroidManifest.xml")))
                pkg = tree.getroot().get("package")
                if pkg and pkg not in packages:
                    packages.append(pkg)
                merge_manifest(man_root, tree, man_seen)
            res = [n for n in names if n.startswith("res/") and not n.endswith("/")]
            if res:
                stem = "%03d-%s" % (k, os.path.basename(path)[:-4])
                tmp = os.path.join(out_dir, "tmp", stem)
                for n in res:
                    dest = os.path.join(tmp, n)
                    os.makedirs(os.path.dirname(dest), exist_ok=True)
                    with open(dest, "wb") as fh:
                        fh.write(aar.read(n))
                subprocess.check_call([aapt2, "compile", "--dir", os.path.join(tmp, "res"),
                                       "-o", os.path.join(out_dir, "res", stem + ".zip")])
    shutil.rmtree(os.path.join(out_dir, "tmp"), ignore_errors=True)
    with open(os.path.join(out_dir, "packages.txt"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(packages) + "\n")
    ET.ElementTree(man_root).write(os.path.join(out_dir, "manifest.xml"), encoding="utf-8",
                                   xml_declaration=True)
    print("androidx-bundle: %d classes (%d shadowed duplicates), %d aar packages"
          % (len(seen_classes), dup, len(packages)))
    # d8 notes missing optional classes and newer Kotlin metadata: keep them
    # in d8.log, not on the terminal.
    with open(os.path.join(out_dir, "d8.log"), "w", encoding="utf-8") as log:
        rc = subprocess.call([d8, "--release", "--min-api", min_api, "--lib", android_jar,
                              "--output", os.path.join(out_dir, "dex"),
                              os.path.join(out_dir, "classes.jar")], stdout=log, stderr=log)
    if rc != 0:
        sys.exit("androidx-bundle: d8 failed, see %s" % os.path.join(out_dir, "d8.log"))
    with open(stamp_path, "w", encoding="utf-8") as fh:
        fh.write(stamp)


if __name__ == "__main__":
    main()