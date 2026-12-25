#!/bin/bash
# Builds the receiver in release mode and wraps it as build/Wireless Trackpad.app.
# No codesign with an identity: the linker's ad-hoc signature is enough to run
# locally. Accessibility trust is tied to that signature, so after a rebuild
# macOS may ask for Accessibility again.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/Wireless Trackpad.app"

swift build -c release --product TrackpadReceiver
BIN="$(swift build -c release --show-bin-path)/TrackpadReceiver"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/TrackpadReceiver"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>dev.wirelesstrackpad.receiver</string>
    <key>CFBundleName</key>
    <string>Wireless Trackpad</string>
    <key>CFBundleDisplayName</key>
    <string>Wireless Trackpad</string>
    <key>CFBundleExecutable</key>
    <string>TrackpadReceiver</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Wireless Trackpad listens on your local network so your paired iPhone can find this Mac and move its pointer.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_wtrackpad._udp</string>
    </array>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist"
codesign -dv "$APP/Contents/MacOS/TrackpadReceiver" 2>&1 | grep -E "^(Signature|Identifier|CodeDirectory)" || true
echo "Built $PWD/$APP"
