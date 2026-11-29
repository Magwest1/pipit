#!/usr/bin/env python3
"""Reject incomplete app bundles and build-machine dynamic library references."""
import plistlib
from pathlib import Path
import re
import subprocess
import sys
app = Path(sys.argv[1]).resolve()
contents = app / "Contents"
for item in ["MacOS/Pipit", "MacOS/PipitOCR", "Frameworks/Cmlx.framework/Resources/default.metallib", "Resources/AppIcon.icns", "Frameworks/Sparkle.framework/Sparkle",
             "Frameworks/Sparkle.framework/Autoupdate",
             "Frameworks/Sparkle.framework/Updater.app/Contents/MacOS/Updater",
             "Frameworks/Sparkle.framework/XPCServices/Installer.xpc/Contents/MacOS/Installer",
             "Frameworks/Sparkle.framework/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"]:
    assert (contents / item).is_file(), f"Missing {item}"
info = plistlib.loads((contents / "Info.plist").read_bytes())
assert info["CFBundleIdentifier"] == "io.github.magwest1.pipit"
assert info["CFBundleShortVersionString"] == (Path(__file__).resolve().parents[1] / "version.txt").read_text().strip()
bundles = list((contents / "Resources").glob("*.bundle"))
assert bundles, "Missing SwiftPM resource bundles"
for bundle in bundles: assert (bundle / "Contents/Info.plist").is_file(), str(bundle)
binaries = list((contents / "MacOS").iterdir()) + list((contents / "Frameworks").rglob("*.dylib"))
binaries += [contents / "Frameworks/Cmlx.framework/Versions/A/Cmlx"]
binaries += [path for path in (contents / "Frameworks/Sparkle.framework/Versions/B").rglob("*")
             if path.is_file() and path.name in {"Sparkle", "Autoupdate", "Updater", "Installer", "Downloader"}]
for binary in binaries:
    assert "arm64" in subprocess.check_output(["lipo", "-archs", str(binary)], text=True)
    lines = subprocess.check_output(["otool", "-L", str(binary)], text=True).splitlines()[1:]
    for line in lines:
        if line.strip().endswith(":"): continue
        dependency = line.strip().split(" (compatibility")[0]
        if dependency.startswith(("/System/Library/", "/usr/lib/")): continue
        if dependency.startswith("@rpath/"):
            assert (contents / "Frameworks" / dependency[len("@rpath/"):]).is_file(), dependency
        elif dependency.startswith("@loader_path/"):
            target = (binary.parent / dependency[len("@loader_path/"):]).resolve()
            assert target.is_relative_to(contents) and target.is_file(), dependency
        elif dependency.startswith("@executable_path/"):
            target = (contents / "MacOS" / dependency[len("@executable_path/"):]).resolve()
            assert target.is_relative_to(contents) and target.is_file(), dependency
        else: raise AssertionError(f"Nonportable dependency: {dependency}")
    load = subprocess.check_output(["otool", "-l", str(binary)], text=True)
    paths = re.findall(r"^\s*path (.*?) \(offset \d+\)$", load, re.MULTILINE)
    for path in paths:
        assert not any(x in path for x in ["/Users/", "/private/", "/Applications/", "/opt/homebrew/", "/.build/", "/.cache/"]), path
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
print("Bundle structure, resources, arm64 binaries, dynamic libraries, and signature verified.")
