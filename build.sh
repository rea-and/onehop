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

# Compile for this Mac by default. Set ARCHS="arm64 x86_64" for a universal app.
ARCHS="${ARCHS:-$(uname -m)}"
BINARY="OneHop.app/Contents/MacOS/OneHop"
SLICES_DIR="$(mktemp -d)"
trap 'rm -rf "$SLICES_DIR"' EXIT
SLICES=()
for ARCH in $ARCHS; do
  case "$ARCH" in
    arm64|x86_64) ;;
    *) echo "Unsupported architecture: $ARCH"; exit 1 ;;
  esac
  swiftc -O Sources/*.swift -o "$SLICES_DIR/$ARCH" -target "$ARCH-apple-macosx13.0"
  SLICES+=("$SLICES_DIR/$ARCH")
done
lipo -create "${SLICES[@]}" -output "$BINARY"

# Sign the app. Ad-hoc by default, which is enough to run it on this Mac.
# To distribute it, set SIGN_IDENTITY to a "Developer ID Application" certificate and notarize the result.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "OneHop.app"
else
  codesign --force --options runtime --timestamp --entitlements "OneHop.entitlements" --sign "$SIGN_IDENTITY" "OneHop.app"
fi

echo "Build complete: OneHop.app"
