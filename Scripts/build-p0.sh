#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-standard}
case "$mode" in standard|sandbox|sandbox-preferences) ;; *) echo 'Use standard, sandbox or sandbox-preferences' >&2; exit 2;; esac
app=".build/$mode/DockKeysP0.app"
mkdir -p "$app/Contents/MacOS" .build/ModuleCache
swift build --product DockKeysP0 --arch arm64
bin_dir=$(swift build --show-bin-path --arch arm64)
cp "$bin_dir/DockKeysP0" "$app/Contents/MacOS/DockKeysP0"
cp App/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
rm -rf "$app/Contents/Resources/DockKeys_DockKeysCore.bundle"
cp -R "$bin_dir/DockKeys_DockKeysCore.bundle" "$app/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Add :DockKeysBuildMode string $mode" "$app/Contents/Info.plist"
if [[ "$mode" == sandbox-preferences ]]; then
 codesign --force --sign - --entitlements App/SandboxPreferences.entitlements "$app"
elif [[ "$mode" == sandbox ]]; then
 codesign --force --sign - --entitlements App/Sandbox.entitlements "$app"
else
 codesign --force --sign - "$app"
fi
printf '%s\n' "$PWD/$app"
