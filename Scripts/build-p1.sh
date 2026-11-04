#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-debug}"
case "$configuration" in
 debug) app=".build/p1/DockKeys.app" ;;
 release) app=".build/p1-release/DockKeys.app" ;;
 *) echo "Usage: $0 [debug|release]" >&2; exit 2 ;;
esac
if [[ "$configuration" == release ]]; then
 source_commit=$(git rev-parse HEAD)
 if [[ -n "$(git status --porcelain)" ]]; then
  echo "Release builds require a clean, committed source tree." >&2; exit 1
 fi
fi
swift build --product DockKeys --arch arm64 -c "$configuration"
bin_dir=$(swift build --show-bin-path --arch arm64 -c "$configuration")
if [[ "$configuration" == release ]]; then rm -rf "$app"; fi
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/DockKeys" "$app/Contents/MacOS/DockKeys"
cp App/P1Info.plist "$app/Contents/Info.plist"
if [[ "$configuration" == release ]]; then
 if [[ "$(git rev-parse HEAD)" != "$source_commit" || -n "$(git status --porcelain)" ]]; then
  echo "Source changed during the release build; rebuild from a clean commit." >&2; exit 1
 fi
 /usr/libexec/PlistBuddy -c "Add :DockKeysSourceCommit string $source_commit" "$app/Contents/Info.plist"
 /usr/libexec/PlistBuddy -c "Add :DockKeysSourceClean bool true" "$app/Contents/Info.plist"
fi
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
