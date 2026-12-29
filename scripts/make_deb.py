#!/usr/bin/env python3
"""Build jailbreak .deb packages (rootful + rootless) for MusePlugin."""
import io
import os
import tarfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = "2.0.0"
PKG = "com.yg.museplugin"
DYLIB = os.path.join(ROOT, "MusePlugin.dylib")
PLIST = os.path.join(ROOT, "MusePlugin.plist")


def tar_gz(entries, out_path):
    with tarfile.open(out_path, "w:gz") as tf:
        for arcname, src in entries:
            info = tf.gettarinfo(src, arcname=arcname)
            info.uid = 0
            info.gid = 0
            info.uname = "root"
            info.gname = "wheel"
            info.mtime = int(time.time())
            with open(src, "rb") as fh:
                tf.addfile(info, fh)


def write_ar(path, members):
    with open(path, "wb") as fh:
        fh.write(b"!<arch>\n")
        ts = int(time.time())
        for name, data in members:
            header = ("%-16s%-12d%-6d%-6d%-8s%-10d`\n" % (name, ts, 0, 0, "100644", len(data))).encode()
            fh.write(header)
            fh.write(data)
            if len(data) % 2:
                fh.write(b"\n")


def build(prefix, suffix):
    base = prefix.rstrip("/")
    lib_dir = (base + "/" if base else "") + "Library/MobileSubstrate/DynamicLibraries"
    data_dir = os.path.join(ROOT, "build_deb", suffix)
    os.makedirs(data_dir, exist_ok=True)

    target_dir = os.path.join(data_dir, lib_dir.lstrip("/"))
    os.makedirs(target_dir, exist_ok=True)

    import shutil
    shutil.copyfile(DYLIB, os.path.join(target_dir, "MusePlugin.dylib"))
    shutil.copyfile(PLIST, os.path.join(target_dir, "MusePlugin.plist"))

    control = (
        "Package: %s\n"
        "Name: Muse in WeChat\n"
        "Version: %s\n"
        "Architecture: iphoneos-arm64\n"
        "Description: Floating Muse (meta.ai) entry inside WeChat\n"
        "Maintainer: yg\n"
        "Author: yg\n"
        "Section: Tweaks\n"
        "Depends: mobilesubstrate\n"
        % (PKG, VERSION)
    )
    control_path = os.path.join(data_dir, "control")
    with open(control_path, "w") as fh:
        fh.write(control)

    control_tgz = os.path.join(data_dir, "control.tar.gz")
    data_tgz = os.path.join(data_dir, "data.tar.gz")
    tar_gz([("./control", control_path)], control_tgz)

    entries = []
    for root, _, files in os.walk(data_dir):
        if "/" in root and os.path.basename(root) == "build_deb":
            continue
        for name in files:
            full = os.path.join(root, name)
            rel = os.path.relpath(full, data_dir)
            if rel.startswith("control") or rel in ("data.tar.gz", "control.tar.gz") or rel.endswith(".deb"):
                continue
            entries.append(("./" + rel, full))
    tar_gz(sorted(entries), data_tgz)

    out = os.path.join(ROOT, "%s_%s_iphoneos-arm64.deb" % (PKG + suffix, VERSION))
    write_ar(out, [
        ("debian-binary", b"2.0\n"),
        ("control.tar.gz", open(control_tgz, "rb").read()),
        ("data.tar.gz", open(data_tgz, "rb").read()),
    ])
    print("built", out)


def main():
    build("", "")
    build("var/jb", "-rootless")


if __name__ == "__main__":
    main()
