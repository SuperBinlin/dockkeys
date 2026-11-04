#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=".build/p1/DockKeys.app"
swift build --product DockKeys --arch arm64
bin_dir=$(swift build --show-bin-path --arch arm64)
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/DockKeys" "$app/Contents/MacOS/DockKeys"
cp App/P1Info.plist "$app/Contents/Info.plist"
brand_dir=".build/brand"
mkdir -p "$brand_dir" "$app/Contents/Resources"
resource_bundle="$bin_dir/DockKeys_DockKeysCore.bundle"
rm -rf "$app/Contents/Resources/DockKeys_DockKeysCore.bundle"
cp -R "$resource_bundle" "$app/Contents/Resources/"
swiftc Sources/DockKeysP1/BrandMark.swift Scripts/render-brand.swift -o "$brand_dir/render-brand"
"$brand_dir/render-brand" "$brand_dir/DockKeys.iconset"
iconutil -c icns "$brand_dir/DockKeys.iconset" -o "$app/Contents/Resources/DockKeys.icns"
codesign --force --sign - --entitlements App/P1.entitlements "$app"
printf '%s\n' "$PWD/$app"
