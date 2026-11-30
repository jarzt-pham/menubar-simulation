#!/bin/bash
# Build MenuLife.app (no Dock icon, lives only in the menu bar)
set -euo pipefail
cd "$(dirname "$0")"

APP=MenuLife.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O main.swift -o "$APP/Contents/MacOS/MenuLife"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>MenuLife</string>
    <key>CFBundleIdentifier</key><string>local.menulife</string>
    <key>CFBundleExecutable</key><string>MenuLife</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

echo "Built $APP. Run: open $APP"
