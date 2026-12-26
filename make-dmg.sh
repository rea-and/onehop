#!/bin/bash
# Builds a universal OneHop.app and packs it into build/OneHop-<version>.dmg.
set -euo pipefail
cd "$(dirname "$0")"

ARCHS="arm64 x86_64" ./build.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
DMG="build/OneHop-$VERSION.dmg"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

ditto "OneHop.app" "$STAGING/OneHop.app"
ln -s /Applications "$STAGING/Applications"
mkdir -p build
hdiutil create -volname "OneHop" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"

if [[ "${SIGN_IDENTITY:--}" != "-" ]]; then
  codesign --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

echo "DMG ready: $DMG"
