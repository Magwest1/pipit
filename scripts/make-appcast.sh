#!/usr/bin/env bash
# Sign the exact notarized ZIP that is uploaded to GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SPARKLE_PRIVATE_KEY:?Set the release environment SPARKLE_PRIVATE_KEY secret}"
version="$(tr -d '[:space:]' < version.txt)"
tag="${TAG:-v$version}"
test "$tag" = "v$version"
feed=build/updates
rm -rf "$feed"
mkdir -p "$feed"
cp "build/Pipit-$version.zip" "$feed/"
cp CHANGELOG.md "$feed/Pipit-$version.md"
printf '%s' "$SPARKLE_PRIVATE_KEY" | .build/artifacts/sparkle/Sparkle/bin/generate_appcast \
  --ed-key-file - --maximum-deltas 0 --embed-release-notes \
  --download-url-prefix "https://github.com/Magwest1/pipit/releases/download/$tag/" \
  --full-release-notes-url "https://github.com/Magwest1/pipit/releases/tag/$tag" \
  "$feed"
test -s "$feed/appcast.xml"
# generate_appcast can warn and succeed when signing keys do not match.
# Refuse to publish a feed that would strand installed clients.
python3 - "$feed/appcast.xml" "$version" <<'PY'
import base64
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
feed, version = sys.argv[1:]
items = ET.parse(feed).findall("channel/item")
assert len(items) == 1, "Expected one release in the update feed"
item = items[0]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
enclosure = item.find("enclosure")
assert enclosure is not None, "Missing update archive"
signature = enclosure.get(ns + "edSignature", "")
assert len(base64.b64decode(signature, validate=True)) == 64, "Missing archive signature; check Sparkle keys"
assert enclosure.get("url") == f"https://github.com/Magwest1/pipit/releases/download/v{version}/Pipit-{version}.zip"
assert int(enclosure.get("length", "0")) == Path(f"build/Pipit-{version}.zip").stat().st_size
PY
cp "$feed/appcast.xml" build/appcast.xml
