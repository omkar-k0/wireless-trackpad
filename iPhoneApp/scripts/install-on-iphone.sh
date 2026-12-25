#!/bin/bash
# Builds the iPhone app in release mode, signs it with your Apple Developer
# team and installs it on an iPhone connected by cable or on the same network.
#
#   install-on-iphone.sh TEAM_ID [DEVICE]
#
# TEAM_ID is the ten-character team identifier Xcode shows under Signing.
# DEVICE is a name or identifier from `xcrun devicectl list devices`; without
# it the first connected iPhone is used. A free Apple ID team's profile
# expires after 7 days; run the script again to renew it.
set -euo pipefail

[ $# -ge 1 ] && [ $# -le 2 ] || { echo "usage: $0 TEAM_ID [DEVICE]" >&2; exit 2; }
TEAM="$1"
DEVICE="${2:-}"

cd "$(dirname "$0")/.."
DERIVED="build/DerivedData"
APP="$DERIVED/Build/Products/Release-iphoneos/Trackpad.app"

if [ -z "$DEVICE" ]; then
    LIST="$(mktemp)"
    trap 'rm -f "$LIST"' EXIT
    xcrun devicectl list devices --json-output "$LIST" >/dev/null
    DEVICE="$(/usr/bin/python3 -c '
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
for d in devices:
    if d["hardwareProperties"].get("deviceType") == "iPhone" and d["connectionProperties"].get("tunnelState") != "unavailable":
        print(d["identifier"]); break
' "$LIST")"
    [ -n "$DEVICE" ] || { echo "No connected iPhone found. Connect it and unlock it, or name it as DEVICE." >&2; exit 1; }
fi

xcodebuild -project Trackpad.xcodeproj -scheme Trackpad -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
    DEVELOPMENT_TEAM="$TEAM" -quiet build

xcrun devicectl device install app --device "$DEVICE" "$APP"
xcrun devicectl device process launch --device "$DEVICE" dev.wirelesstrackpad.phone
echo "Installed and opened Trackpad on $DEVICE"
