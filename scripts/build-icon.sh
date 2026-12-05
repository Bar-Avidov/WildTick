#!/bin/bash
# Re-draws the app icon and packs it into Resources/AppIcon.icns.
# Only needed after editing scripts/make-icon.swift — the .icns is kept in the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p Resources
swift scripts/make-icon.swift Resources/AppIcon-1024.png

ICONSET=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s           Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png"    >/dev/null
    sips -z $((s*2)) $((s*2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
