#!/bin/bash
# Builds the universal app with an ad-hoc signature and zips it as the download
# the project page serves, site/download/Wireless-Trackpad.zip. Commit the zip
# with the source it was built from; site/build.sh prints its size and SHA-256
# on the page.
#
# The download is not notarized: notarizing needs a paid Developer ID, so the
# page tells people how to open it the first time.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/Wireless Trackpad.app"
ZIP="../site/download/Wireless-Trackpad.zip"

scripts/make-app.sh --universal
mkdir -p "$(dirname "$ZIP")"
rm -f "$ZIP"
# ditto keeps the bundle's symlinks and signature intact, as Finder's own
# Compress does; zip(1) can break the seal.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "Wrote $(cd "$(dirname "$ZIP")" && pwd)/$(basename "$ZIP")"
shasum -a 256 "$ZIP"
