#!/bin/bash
# Prepares a release of the version in Resources/Info.plist: builds the
# universal app, zips it, signs the zip for Sparkle with the key in the login
# Keychain, and adds the version to appcast.xml.
# Usage: Scripts/release.sh
# Then: upload build/Bifora-<version>-macOS.zip to the GitHub release
# v<version>, and only after that commit and push appcast.xml.
set -euo pipefail
cd "$(dirname "$0")/.."

PLIST=Resources/Info.plist
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
MINIMUM=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$PLIST")
REPO=massimosantin/bifora
ZIP="build/Bifora-$VERSION-macOS.zip"
SIGN=.build/artifacts/sparkle/Sparkle/bin/sign_update

if grep -q "<sparkle:version>$BUILD</sparkle:version>" appcast.xml; then
    echo "appcast.xml ha già la build $BUILD: aumenta CFBundleVersion in $PLIST." >&2
    exit 1
fi

Scripts/build-app.sh release --universal
rm -f "$ZIP"
ditto -c -k --keepParent build/Bifora.app "$ZIP"

# sign_update prints: sparkle:edSignature="…" length="…"
ATTRIBUTES=$("$SIGN" "$ZIP")
DATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
ITEM="        <item>
            <title>Bifora $VERSION</title>
            <pubDate>$DATE</pubDate>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MINIMUM</sparkle:minimumSystemVersion>
            <sparkle:releaseNotesLink>https://github.com/$REPO/releases/tag/v$VERSION</sparkle:releaseNotesLink>
            <enclosure url=\"https://github.com/$REPO/releases/download/v$VERSION/Bifora-$VERSION-macOS.zip\" type=\"application/octet-stream\" $ATTRIBUTES/>
        </item>"

# The newest first, right after the description of the channel.
ITEM="$ITEM" python3 - <<'PY'
import os
path = "appcast.xml"
text = open(path, encoding="utf-8").read()
anchor = "        <language>en</language>\n"
assert anchor in text, "appcast.xml: <language> not found"
text = text.replace(anchor, anchor + os.environ["ITEM"] + "\n", 1)
open(path, "w", encoding="utf-8").write(text)
PY

echo "Pronto: $ZIP"
echo "1. gh release create v$VERSION $ZIP docs/manual/*.pdf --title \"Bifora $VERSION\" --notes-file <note>"
echo "2. git commit appcast.xml e push: da quel momento le copie installate vedono l'aggiornamento."
