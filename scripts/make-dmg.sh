#!/usr/bin/env bash
set -euo pipefail
app="${1:?Usage: $0 app output.dmg}"
dmg="${2:?Usage: $0 app output.dmg}"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Pipit.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname Pipit -srcfolder "$stage" -ov -format UDZO "$dmg"
