#!/bin/bash
# Packages build/Pulse.app into build/Pulse-<version>.dmg with an Applications shortcut.
# If NOTARY_PROFILE is set (a `xcrun notarytool store-credentials` profile) and the app
# was signed with a Developer ID, the DMG is also notarized and stapled.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Pulse.app"
[ -d "$APP" ] || { echo "Run Scripts/bundle.sh first"; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="build/Pulse-$VERSION.dmg"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "Pulse $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null

if [ -n "${SIGN_IDENTITY:-}" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG"
fi
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
echo "Created $DMG"
