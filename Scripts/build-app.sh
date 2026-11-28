#!/bin/bash
# Builds Bifora and wraps it in build/Bifora.app.
# Usage: Scripts/build-app.sh [release|debug] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
RUN=0
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG="$arg" ;;
        --run) RUN=1 ;;
        *) echo "Argomento sconosciuto: $arg" >&2; exit 2 ;;
    esac
done

# Use the full Xcode toolchain when the active developer directory is only
# the Command Line Tools (their SwiftPM cannot build this package).
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app && "$(xcode-select -p)" != /Applications/Xcode.app/* ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Bifora"

APP="build/Bifora.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Bifora"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Translations: one .lproj folder per language.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# The manual, opened from Help → Bifora Manual.
cp docs/manual/Bifora-Manual-en.pdf docs/manual/Bifora-Manuale-it.pdf "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Creato $APP"
if [[ "$RUN" == 1 ]]; then
    open "$APP"
fi
