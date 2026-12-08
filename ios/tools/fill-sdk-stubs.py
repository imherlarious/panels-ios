#!/usr/bin/env python3
"""theos' iPhoneOS9.3.sdk is a stub SDK: it carries .tbd link stubs instead of
the system libraries. libSystem re-exports about forty of them and a few have no
stub at all, so linking stops with

    ld: file not found: /usr/lib/system/liblaunch.dylib for architecture armv7

A text .tbd stub of our own is not enough: this ld reads the re-exported files as
Mach-O and rejects the text. So each missing library gets a real, empty armv7
dylib stub built with the same cross toolchain. Nothing from it goes into the
app - only the link needs the file, and the device has the real library.

    python3 tools/fill-sdk-stubs.py <iPhoneOS9.3.sdk> <toolchain>/bin
"""

import os
import re
import subprocess
import sys
import tempfile

SOURCE = "int panels_sdk_stub;\n"


def referenced(sdk):
    """Every library path a .tbd in the SDK mentions."""
    seen = set()
    for root, dirs, files in os.walk(sdk):
        for name in files:
            if not name.endswith(".tbd"):
                continue
            try:
                with open(os.path.join(root, name), encoding="utf-8", errors="ignore") as handle:
                    text = handle.read()
            except OSError:
                continue
            for found in re.findall(r"/usr/lib/[A-Za-z0-9_./+-]+\.dylib", text):
                seen.add(found)
    return seen


def stub(toolchain, sdk, path, workdir):
    """Build an empty armv7 dylib at the SDK's copy of path."""
    source = os.path.join(workdir, "stub.c")
    obj = os.path.join(workdir, "stub.o")
    with open(source, "w") as handle:
        handle.write(SOURCE)
    subprocess.check_call(
        [os.path.join(toolchain, "clang"), "-target", "armv7-apple-ios9.0",
         "-isysroot", sdk, "-marm", "-c", source, "-o", obj]
    )
    target = os.path.join(sdk, path.lstrip("/"))
    parent = os.path.dirname(target)
    if not os.path.isdir(parent):
        return False
    subprocess.check_call(
        [os.path.join(toolchain, "ld"), "-dylib", "-arch", "armv7",
         "-syslibroot", sdk, "-o", target, "-install_name", path, obj]
    )
    return True


def main(argv):
    if len(argv) != 3:
        sys.stderr.write("usage: fill-sdk-stubs.py <iPhoneOSxxx.sdk> <toolchain>/bin\n")
        return 2
    sdk, toolchain = argv[1], argv[2]
    if not os.path.isdir(sdk):
        sys.stderr.write("fill-sdk-stubs.py: no such SDK: %s\n" % sdk)
        return 1
    if not os.path.isfile(os.path.join(toolchain, "clang")):
        sys.stderr.write("fill-sdk-stubs.py: no clang in %s\n" % toolchain)
        return 1

    made = 0
    with tempfile.TemporaryDirectory() as workdir:
        for path in sorted(referenced(sdk)):
            # The SDK names a stub after the library without .dylib: libcache.tbd
            # for /usr/lib/system/libcache.dylib.
            base = os.path.join(sdk, path.lstrip("/"))
            if base.endswith(".dylib"):
                base = base[: -len(".dylib")]
            if (os.path.exists(base + ".dylib") or os.path.exists(base + ".tbd")):
                continue
            if stub(toolchain, sdk, path, workdir):
                made += 1
                print("    %s" % path)
    print("    %d empty stub(s) written" % made)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
