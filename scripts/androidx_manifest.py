#!/usr/bin/env python3
"""Merge the androidx bundle manifest into the app manifest.

  androidx_manifest.py APP_MANIFEST BUNDLE_MANIFEST OUT

Permissions and <application> children from the bundle are appended unless
the app already declares the same element name; ${applicationId} becomes the
app package.
"""
import sys
import xml.etree.ElementTree as ET

ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)
NAME = "{%s}name" % ANDROID


def main():
    app_path, bundle_path, out_path = sys.argv[1:4]
    app = ET.parse(app_path)
    root = app.getroot()
    package = root.get("package")
    application = root.find("application")
    have = {(e.tag, e.get(NAME)) for e in root}
    have |= {("app", e.tag, e.get(NAME)) for e in application}
    bundle = ET.parse(bundle_path).getroot()
    for e in bundle:
        if e.tag == "application":
            continue
        if (e.tag, e.get(NAME)) not in have:
            root.insert(0, e)
    for e in bundle.find("application"):
        if ("app", e.tag, e.get(NAME)) not in have:
            application.append(e)
    text = ET.tostring(root, encoding="unicode").replace("${applicationId}", package)
    with open(out_path, "w", encoding="utf-8") as fh:
        fh.write('<?xml version="1.0" encoding="utf-8"?>\n' + text)


if __name__ == "__main__":
    main()
