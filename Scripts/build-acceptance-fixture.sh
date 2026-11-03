#!/bin/bash
# Disposable app for manual bookmark relocation testing. Does not alter Dock or settings.
set -euo pipefail
cd "$(dirname "$0")/.."
fixture_root="$PWD/.build/p1-acceptance"
fixture_app="$fixture_root/Original/DockKeys Acceptance.app"
if [[ -e "$fixture_root" ]]; then
    echo "Fixture directory already exists; keep it until the acceptance run is recorded: $fixture_root" >&2
    exit 1
fi
mkdir -p "$fixture_app/Contents/MacOS" "$fixture_root/Moved"
cat > "$fixture_root/main.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let menu = NSMenu()
let item = NSMenuItem()
let applicationMenu = NSMenu()
applicationMenu.addItem(withTitle: "Quit Acceptance", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.submenu = applicationMenu
menu.addItem(item)
app.mainMenu = menu
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
window.title = "DockKeys Acceptance"
window.contentView = NSTextField(labelWithString: "Temporary application for P1 acceptance")
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
app.run()
SWIFT
swiftc -target arm64-apple-macos15.2 "$fixture_root/main.swift" -o "$fixture_app/Contents/MacOS/Acceptance"
cat > "$fixture_app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.dockkeys.acceptance.fixture</string>
<key>CFBundleName</key><string>DockKeys Acceptance</string>
<key>CFBundleExecutable</key><string>Acceptance</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.2</string>
</dict></plist>
PLIST
codesign --force --sign - "$fixture_app"
printf '%s\n' "$fixture_app"
