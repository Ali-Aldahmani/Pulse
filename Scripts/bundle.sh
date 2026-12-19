#!/bin/bash
# Builds Pulse.app (arm64, release) into build/.
# SIGN_IDENTITY: codesign identity, default "-" (ad-hoc). Use "Developer ID Application: …" for releases.
# VERSION: marketing version, default from git tag or 0.1.0.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Pulse"

APP="build/Pulse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Pulse"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Support/Info.plist > "$APP/Contents/Info.plist"
if [ -f Support/AppIcon.icns ]; then cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi

if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - --options runtime "$APP"
else
  codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION build $BUILD, signed with '$SIGN_IDENTITY')"
