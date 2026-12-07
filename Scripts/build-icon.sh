#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/CreateVideo.iconset"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        magick -background none Resources/CreateVideo.svg -resize "${pixels}x${pixels}" "PNG32:$stage/CreateVideo.iconset/icon_${size}x${size}$suffix.png"
    done
done
python3 - "$stage" <<'PACK'
import struct
import sys
from pathlib import Path

stage = Path(sys.argv[1])
iconset = stage / "CreateVideo.iconset"
chunks = []
for kind, size, retina in [
    ("icp4", 16, False), ("icp5", 32, False), ("icp6", 32, True), ("ic07", 128, False),
    ("ic08", 256, False), ("ic09", 512, False), ("ic10", 512, True), ("ic11", 16, True),
    ("ic12", 32, True), ("ic13", 128, True), ("ic14", 256, True)
]:
    suffix = "@2x" if retina else ""
    png = (iconset / f"icon_{size}x{size}{suffix}.png").read_bytes()
    chunks.append(struct.pack(">4sI", kind.encode(), len(png) + 8) + png)
payload = b"".join(chunks)
(stage / "AppIcon.icns").write_bytes(struct.pack(">4sI", b"icns", len(payload) + 8) + payload)
PACK
cp "$stage/AppIcon.icns" AppIcon.icns
cp "$stage/CreateVideo.iconset/icon_128x128.png" Resources/CreateVideoMark.png
