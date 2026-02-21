#!/bin/bash

# Clean previous build
rm -rf OneHop.app

# Create App Bundle Structure
mkdir -p OneHop.app/Contents/MacOS
mkdir -p OneHop.app/Contents/Resources

# Copy Info.plist
cp Info.plist OneHop.app/Contents/

# Compile Swift files
swiftc Sources/*.swift -o OneHop.app/Contents/MacOS/OneHop -target arm64-apple-macosx13.0

# Sign the app (ad-hoc signing to run locally)
codesign --force --deep --sign - OneHop.app

echo "Build complete: OneHop.app"
