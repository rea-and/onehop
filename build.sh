#!/bin/bash

# Clean previous build
rm -rf Mover.app

# Create App Bundle Structure
mkdir -p Mover.app/Contents/MacOS
mkdir -p Mover.app/Contents/Resources

# Copy Info.plist
cp Info.plist Mover.app/Contents/

# Compile Swift files
swiftc Sources/*.swift -o Mover.app/Contents/MacOS/Mover -target arm64-apple-macosx13.0

# Sign the app (ad-hoc signing to run locally)
codesign --force --deep --sign - Mover.app

echo "Build complete: Mover.app"
