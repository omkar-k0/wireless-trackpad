#!/bin/bash
# Packages the receiver with make-app.sh (ad-hoc signature, nothing installed),
# checks the bundle, then runs the executable inside it and waits for the
# pairing window. It does not go through LaunchServices, so opening the app
# again while it runs is not covered. Needs a logged-in desktop session; it
# posts no pointer events.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build/Wireless Trackpad.app"
PLIST="$APP/Contents/Info.plist"
fail() { echo "FAIL: $*" >&2; exit 1; }
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST"; }

scripts/make-app.sh

[ "$(value CFBundleIdentifier)" = dev.wirelesstrackpad.receiver ] || fail "bundle identifier"
[ "$(value CFBundleDisplayName)" = "Wireless Trackpad" ] || fail "display name"
[ "$(value LSUIElement)" = true ] || fail "LSUIElement should keep it out of the Dock"
[ -x "$APP/Contents/MacOS/$(value CFBundleExecutable)" ] || fail "executable missing"
value NSLocalNetworkUsageDescription >/dev/null || fail "local network description missing"
codesign --verify --strict "$APP" || fail "signature does not verify"
SIGNATURE="$(codesign -dv "$APP" 2>&1)"
grep -qx "Identifier=dev.wirelesstrackpad.receiver" <<<"$SIGNATURE" || fail "signature identifier"

WORK="$(mktemp -d)"
LOG="$WORK/receiver.log"
cleanup() {
    if [ -n "${PID:-}" ]; then kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; fi
    rm -rf "$WORK"
}
trap cleanup EXIT

# Run from inside the bundle, so it sees itself as the app bundle, with no flags: a
# separate data folder, a free port and its own name keep it apart from a
# receiver already running; dry run posts no events.
"$APP/Contents/MacOS/TrackpadReceiver" --data-dir "$WORK/data" --port 0 --name "Package Test" --dry-run >"$LOG" 2>&1 &
PID=$!
for _ in $(seq 1 50); do
    grep -q "EVENT pairing-window opened" "$LOG" && break
    sleep 0.2
done
grep -q "EVENT pairing-window opened" "$LOG" || { cat "$LOG" >&2; fail "the bundle did not open its pairing window"; }

# The bare binary, as tests run it, stays a menu-bar app.
BARE="$(swift build -c release --show-bin-path)/TrackpadReceiver"
"$BARE" --data-dir "$WORK/bare" --port 0 --name "Package Test" --dry-run >"$WORK/bare.log" 2>&1 &
BARE_PID=$!
for _ in $(seq 1 50); do grep -q "EVENT listening" "$WORK/bare.log" && break; sleep 0.2; done
sleep 1
kill "$BARE_PID" 2>/dev/null || true
wait "$BARE_PID" 2>/dev/null || true
grep -q "EVENT listening" "$WORK/bare.log" || { cat "$WORK/bare.log" >&2; fail "the bare binary did not start"; }
! grep -q "EVENT pairing-window opened" "$WORK/bare.log" || fail "the bare binary opened the pairing window unasked"

echo "PASS: bundle signed and verified, opens to the pairing window; bare binary does not"
