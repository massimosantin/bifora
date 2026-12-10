#!/bin/bash
# Builds Bifora and wraps it in build/Bifora.app.
# Usage: Scripts/build-app.sh [release|debug] [--universal] [--run]
#   --universal  one app for Apple silicon and Intel, as releases are made
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
RUN=0
ARCHS=()
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG="$arg" ;;
        --universal) ARCHS=(--arch arm64 --arch x86_64) ;;
        --run) RUN=1 ;;
        *) echo "Argomento sconosciuto: $arg" >&2; exit 2 ;;
    esac
done

# Use the full Xcode toolchain when the active developer directory is only
# the Command Line Tools (their SwiftPM cannot build this package).
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app && "$(xcode-select -p)" != /Applications/Xcode.app/* ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/Bifora"
SPARKLE=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"

APP="build/Bifora.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Bifora"
# Sparkle, for the automatic updates, with its links kept.
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle-LICENSE.txt"
# The notices of what Bifora uses, opened from Help → Acknowledgements.
cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Translations: one .lproj folder per language.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
# The manual, opened from Help → Bifora Manual.
cp docs/manual/Bifora-Manual-en.pdf docs/manual/Bifora-Manuale-it.pdf "$APP/Contents/Resources/"
# The certificate of Scripts/make-signing-identity.sh, when it is there, keeps
# the app's identity (and the permissions macOS granted) across builds;
# without it the signature is ad hoc.
IDENTITY="Bifora Code Signing"
security find-certificate -c "$IDENTITY" >/dev/null 2>&1 || IDENTITY="-"
codesign --force --deep --sign "$IDENTITY" "$APP" >/dev/null 2>&1 \
    || { echo "Firma non riuscita (identità: $IDENTITY)" >&2; exit 1; }

echo "Creato $APP"
if [[ "$RUN" == 1 ]]; then
    open "$APP"
fi
