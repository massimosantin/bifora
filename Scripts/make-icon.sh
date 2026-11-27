#!/bin/bash
# Rebuilds Resources/AppIcon.icns from the drawing in Resources/AppIcon.svg.
# Run it after changing the drawing; the .icns is kept in the repository so
# that building the app does not need this step.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app && "$(xcode-select -p)" != /Applications/Xcode.app/* ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

SET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    swift Scripts/render-svg.swift Resources/AppIcon.svg "$SET/icon_${size}x${size}.png" "$size"
    swift Scripts/render-svg.swift Resources/AppIcon.svg "$SET/icon_${size}x${size}@2x.png" "$((size * 2))"
done
iconutil --convert icns --output Resources/AppIcon.icns "$SET"
rm -rf "$(dirname "$SET")"
echo "Creato Resources/AppIcon.icns"
