#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -m)" == arm64 ]] || { echo "Pipit OCR requires Apple silicon" >&2; exit 1; }
mkdir -p .cache/upstream .cache/release
for spec in mlx-swift:0.31.3 mlx-swift-lm:3.31.3; do
  name="${spec%:*}"; version="${spec#*:}"; target=".cache/upstream/$name"
  if [ ! -d "$target/.git" ]; then git clone --depth 1 --branch "$version" "https://github.com/ml-explore/$name.git" "$target"; fi
  test "$(git -C "$target" describe --tags --exact-match HEAD)" = "$version"
done
archive=.cache/Cmlx.xcframework.zip
if [ ! -f "$archive" ]; then curl -fL --retry 3 https://github.com/ml-explore/mlx-swift/releases/download/0.31.3/Cmlx.xcframework.zip -o "$archive"; fi
printf '%s  %s\n' e0fa04cb5bb2da239691c62c441b1742ff53d701267ba0612bfc8a6b81396d61 "$archive" | shasum -a 256 -c -
if [ ! -d .cache/release/Cmlx.xcframework ]; then ditto -x -k "$archive" .cache/release; fi
python3 scripts/prepare-mlx.py
xcrun swift build --package-path .cache/worker -c release --arch arm64 --build-system swiftbuild
# Retain exact transitive versions for subsequent builds and CI.
cp .cache/worker/Package.resolved OCRWorker/Package.resolved
