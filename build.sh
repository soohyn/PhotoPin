#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT="$PWD/.build"
APP="$OUT/PhotoPin.app"
export CLANG_MODULE_CACHE_PATH="$OUT/Modules"
mkdir -p "$OUT/PhotoPin.iconset" "$APP/Contents/MacOS" "$APP/Contents/Resources"
plutil -lint Info.plist
cp Info.plist "$APP/Contents/Info.plist"
if [[ -n "${PHOTOPIN_BUNDLE_ID:-}" ]]; then
    plutil -replace CFBundleIdentifier -string "$PHOTOPIN_BUNDLE_ID" "$APP/Contents/Info.plist"
fi
swiftc -swift-version 5 Sources/Artwork.swift Tools/main.swift -o "$OUT/icons"
"$OUT/icons" "$OUT/PhotoPin.iconset"
iconutil -c icns "$OUT/PhotoPin.iconset" -o "$APP/Contents/Resources/PhotoPin.icns"
swiftc -swift-version 5 -warnings-as-errors -target "$(uname -m)-apple-macos14.0" -O Sources/*.swift -o "$APP/Contents/MacOS/PhotoPin"
codesign --force --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
ditto -c -k --keepParent "$APP" "$OUT/PhotoPin-macOS.zip"
