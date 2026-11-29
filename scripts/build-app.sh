#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
identity="${SIGN_IDENTITY:--}"
version="$(tr -d '[:space:]' < version.txt)"
number="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
app=build/Pipit.app
if [ "$identity" != - ]; then
  : "${SPARKLE_PUBLIC_KEY:?Set SPARKLE_PUBLIC_KEY for signed update builds (docs/RELEASING.md)}"
fi
xcrun swift build -c release --arch arm64
bin="$(xcrun swift build -c release --arch arm64 --show-bin-path)"
if [ "${SKIP_OCR:-0}" != 1 ]; then scripts/build-ocr.sh; fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp "$bin/Pipit" "$app/Contents/MacOS/"
sed -e "s/__VERSION__/$version/" -e "s/__BUILD__/$number/" Support/Info.plist > "$app/Contents/Info.plist"
if [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
  python3 - <<'KEY'
import base64
import os
assert len(base64.b64decode(os.environ["SPARKLE_PUBLIC_KEY"], validate=True)) == 32, "Invalid Sparkle public key"
KEY
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$app/Contents/Info.plist"
fi
# Preserve Sparkle's symlinks, nested installer, and XPC services.
sparkle=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
test -d "$sparkle"
ditto "$sparkle" "$app/Contents/Frameworks/Sparkle.framework"
printf 'APPL????' > "$app/Contents/PkgInfo"
xcrun swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
if [ "${SKIP_OCR:-0}" != 1 ]; then
  products="$(xcrun swift build --package-path .cache/worker -c release --arch arm64 --build-system swiftbuild --show-bin-path)"
  cp "$products/PipitOCR" "$app/Contents/MacOS/"
  cp -R "$products/Cmlx.framework" "$app/Contents/Frameworks/"
  for bundle in "$products"/*.bundle; do
    [ -d "$bundle" ] || continue
    test -f "$bundle/Contents/Info.plist"
    cp -R "$bundle" "$app/Contents/Resources/"
  done
  worker="$app/Contents/MacOS/PipitOCR"
  while IFS= read -r path; do
    case "$path" in /Users/*|/private/*|/Library/Developer/*|/Applications/*|/opt/*|*/.build/*) install_name_tool -delete_rpath "$path" "$worker";; esac
  done < <(otool -l "$worker" | awk '/cmd LC_RPATH/{getline; getline; print $2}')
  install_name_tool -add_rpath @executable_path/../Frameworks "$worker"
  test -f "$app/Contents/Frameworks/Cmlx.framework/Resources/default.metallib"
fi
# Include compiler compatibility shims for macOS 14, for both executables.
for executable in "$app/Contents/MacOS/"*; do
  xcrun swift-stdlib-tool --copy --scan-executable "$executable" --destination "$app/Contents/Frameworks" --platform macosx
  while IFS= read -r runtime; do
    [ -n "$runtime" ] || continue
    case "$(basename "$runtime")" in libswiftCompatibility*.dylib) cp -n "$runtime" "$app/Contents/Frameworks/" || true;; *) echo "Unexpected runtime: $runtime" >&2; exit 1;; esac
  done < <(xcrun swift-stdlib-tool --print --scan-executable "$executable" --platform macosx)
done
# Ship upstream notices beside the runtime.
python3 - <<'NOTICES'
from pathlib import Path
import shutil
root = Path.cwd()
out = root / "build/Pipit.app/Contents/Resources/ThirdPartyNotices"
out.mkdir(parents=True, exist_ok=True)
shutil.copyfile(root / "docs/THIRD_PARTY.md", out / "README.md")
shutil.copyfile(root / ".build/artifacts/sparkle/Sparkle/LICENSE", out / "Sparkle-LICENSE")
for parent in [root / ".cache/packages", root / ".cache/worker/.build/checkouts"]:
    if not parent.exists(): continue
    for package in parent.iterdir():
        if not package.is_dir(): continue
        for source in package.iterdir():
            if source.is_file() and source.name.upper().startswith(("LICENSE", "NOTICE", "COPYING")):
                target = out / package.name
                target.mkdir(exist_ok=True)
                shutil.copyfile(source, target / source.name)
NOTICES
# Strip developer-toolchain search paths from all shipped Mach-O binaries.
for executable in "$app/Contents/MacOS/"*; do
  while IFS= read -r path; do
    case "$path" in /Users/*|/private/*|/Library/Developer/*|/Applications/*|/opt/*|*/.build/*) install_name_tool -delete_rpath "$path" "$executable";; esac
  done < <(otool -l "$executable" | awk '/cmd LC_RPATH/{getline; getline; print $2}')
  if ! otool -l "$executable" | grep -Fq 'path @executable_path/../Frameworks'; then
    install_name_tool -add_rpath @executable_path/../Frameworks "$executable"
  fi
done
flags=(--force --options runtime)
if [ "$identity" != - ]; then flags+=(--timestamp); fi
# Re-sign Sparkle inside-out with the app's identity for hardened runtime.
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for nested in "$sparkle/XPCServices/Downloader.xpc" "$sparkle/XPCServices/Installer.xpc" \
              "$sparkle/Autoupdate" "$sparkle/Updater.app"; do
  test -e "$nested"
  codesign "${flags[@]}" --sign "$identity" "$nested"
done
codesign "${flags[@]}" --sign "$identity" "$app/Contents/Frameworks/Sparkle.framework"
while IFS= read -r -d '' library; do codesign "${flags[@]}" --sign "$identity" "$library"; done < <(find "$app/Contents/Frameworks" -type f -name '*.dylib' -print0)
if [ -d "$app/Contents/Frameworks/Cmlx.framework" ]; then codesign "${flags[@]}" --sign "$identity" "$app/Contents/Frameworks/Cmlx.framework"; fi
if [ -f "$app/Contents/MacOS/PipitOCR" ]; then codesign "${flags[@]}" --sign "$identity" --identifier io.github.magwest1.pipit.ocr "$app/Contents/MacOS/PipitOCR"; fi
codesign "${flags[@]}" --sign "$identity" --identifier io.github.magwest1.pipit "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "Built $app"
