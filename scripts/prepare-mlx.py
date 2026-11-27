#!/usr/bin/env python3
"""Use Folio's pinned upstream versions and official, checksummed Cmlx binary."""
from pathlib import Path
import shutil
import subprocess
root = Path(__file__).resolve().parents[1]
cache = root / ".cache"
local = cache / "packages"
local.mkdir(parents=True, exist_ok=True)
if not (local / "mlx-swift-lm/.pipit-prepared").exists():
    for name in ("mlx-swift", "mlx-swift-lm"):
        target = local / name
        if target.exists(): shutil.rmtree(target)
        shutil.copytree(cache / "upstream" / name, target, ignore=shutil.ignore_patterns(".git", ".build"))
    mlx = local / "mlx-swift"
    (mlx / "Cmlx.xcframework").symlink_to(cache / "release/Cmlx.xcframework", target_is_directory=True)
    p = mlx / "Package.swift"
    s = p.read_text()
    a = s.index("let cmlx = Target.target(")
    b = s.index("let package = Package(", a)
    p.write_text(s[:a] + 'let cmlx = Target.binaryTarget(name: "Cmlx", path: "Cmlx.xcframework")\n\n' + s[b:])
    p = local / "mlx-swift-lm/Package.swift"
    s = p.read_text()
    original = '.package(url: "https://github.com/ml-explore/mlx-swift", .upToNextMinor(from: "0.31.3"))'
    assert original in s, "Pinned upstream manifest changed"
    p.write_text(s.replace(original, '.package(path: "../mlx-swift")'))
    with (root / "OCRWorker/Patches/mistral3-lightonocr-pinned-3.31.3.patch").open() as patch:
        subprocess.run(["patch", "-p1", "-d", str(local / "mlx-swift-lm")], stdin=patch, check=True)
    (local / "mlx-swift-lm/.pipit-prepared").touch()
build = cache / "worker"
build.mkdir(exist_ok=True)
for source in (root / "OCRWorker/Sources").rglob("*.swift"):
    target = build / "Sources" / source.relative_to(root / "OCRWorker/Sources")
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.exists() or target.read_bytes() != source.read_bytes(): shutil.copyfile(source, target)
s = (root / "OCRWorker/Package.swift").read_text()
for name, version in [("mlx-swift", "0.31.3"), ("mlx-swift-lm", "3.31.3")]:
    s = s.replace(f'.package(url: "https://github.com/ml-explore/{name}", exact: "{version}")', f'.package(path: "../packages/{name}")')
manifest = build / "Package.swift"
if not manifest.exists() or manifest.read_text() != s: manifest.write_text(s)
lock = root / "OCRWorker/Package.resolved"
if lock.exists(): shutil.copyfile(lock, build / "Package.resolved")
