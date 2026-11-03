#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=".build/p1/DockKeys.app"
swift build --product DockKeys --arch arm64
bin_dir=$(swift build --show-bin-path --arch arm64)
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/DockKeys" "$app/Contents/MacOS/DockKeys"
cp App/P1Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --entitlements App/P1.entitlements "$app"
printf '%s\n' "$PWD/$app"
