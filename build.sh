#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# Clean previous build
rm -rf "OneHop.app"

# Create App Bundle Structure
mkdir -p "OneHop.app/Contents/MacOS"
mkdir -p "OneHop.app/Contents/Resources"

# Copy Info.plist
cp "Info.plist" "OneHop.app/Contents/"

ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" ]]; then
  TARGET="arm64-apple-macosx13.0"
elif [[ "$ARCH" == "x86_64" ]]; then
  TARGET="x86_64-apple-macosx13.0"
else
  echo "Unsupported architecture: $ARCH"
  exit 1
fi

# Compile Swift files
swiftc -O Sources/*.swift -o "OneHop.app/Contents/MacOS/OneHop" -target "$TARGET"

# Sign the app. Ad-hoc by default, which is enough to run it on this Mac.
# To distribute it, set SIGN_IDENTITY to a "Developer ID Application" certificate and notarize the result.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "OneHop.app"
else
  codesign --force --options runtime --timestamp --entitlements "OneHop.entitlements" --sign "$SIGN_IDENTITY" "OneHop.app"
fi

echo "Build complete: OneHop.app"
