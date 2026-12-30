#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT="$PWD/.build"
export CLANG_MODULE_CACHE_PATH="$OUT/Modules"
if [[ ! -f "$OUT/PhotoPin.iconset/icon_512x512.png" ]]; then bash build.sh; fi
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -warnings-as-errors Sources/{Artwork,Photos,Sticker,Panels,App,GIF}.swift Tests/main.swift -o "$OUT/verify"
"$OUT/verify" "$OUT"
