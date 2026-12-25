#!/bin/bash
# Builds the receiver in release mode and wraps it as build/Wireless Trackpad.app.
#
#   make-app.sh                      ad-hoc signature, enough to run on this Mac
#   make-app.sh --sign IDENTITY      sign with a certificate from the Keychain,
#                                    such as "Apple Development"
#   make-app.sh --install            also replace /Applications/Wireless Trackpad.app
#   make-app.sh --universal          build one binary for Apple silicon and Intel
#
# Accessibility trust is tied to the signature. An ad-hoc signature changes
# with every build, so macOS asks for Accessibility again after each rebuild;
# a certificate's signature stays the same, so the grant survives rebuilds.
set -euo pipefail

usage() { echo "usage: $0 [--sign IDENTITY] [--install] [--universal]" >&2; exit 2; }

IDENTITY="-"
INSTALL=0
ARCHS=()
while [ $# -gt 0 ]; do
    case "$1" in
        --sign) [ $# -ge 2 ] || usage; IDENTITY="$2"; shift 2 ;;
        --install) INSTALL=1; shift ;;
        --universal) ARCHS=(--arch arm64 --arch x86_64); shift ;;
        *) usage ;;
    esac
done

cd "$(dirname "$0")/.."
APP="build/Wireless Trackpad.app"
INSTALLED="/Applications/Wireless Trackpad.app"

# macOS's bash 3.2 treats an empty array as unset under set -u; the ${a[@]+...}
# form expands to nothing instead of failing.
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --product TrackpadReceiver
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/TrackpadReceiver"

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
# Signing the whole bundle, not only the linker's signature on the binary, seals
# Info.plist and gives the signature the bundle identifier instead of the binary's name.
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
codesign -dv "$APP" 2>&1 | grep -E "^(Identifier|TeamIdentifier|Signature)" || true
echo "Built $PWD/$APP"

if [ "$INSTALL" = 1 ]; then
    # A running copy would keep the old binary; quit it so the next open starts
    # the new one. Matching its path spares receivers run from a build folder.
    pkill -f "^$INSTALLED/Contents/MacOS/TrackpadReceiver" && sleep 1 || true
    rm -rf "$INSTALLED"
    ditto "$APP" "$INSTALLED"
    echo "Installed $INSTALLED"
fi
