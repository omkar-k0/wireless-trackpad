# Wireless Trackpad

Use an iPhone as a trackpad for a Mac over home Wi-Fi. The iPhone app sends
small encrypted UDP packets; a Mac menu-bar app turns them into pointer events.

## Screenshots

| Mac: pair a new phone | iPhone: scan the code | iPhone: the pad |
| --- | --- | --- |
| <img src="docs/screenshots/mac-pairing-window.png" alt="Mac pairing window with a large QR code, a countdown bar reading Expires in 1:58, a New Code button and three numbered pairing steps" width="260"> | <img src="docs/screenshots/iphone-scan.png" alt="iPhone pairing screen with corner brackets marking where to hold the code; in the Simulator, which has no camera, it says No camera available" width="220"> | <img src="docs/screenshots/iphone-pad.png" alt="iPhone pad in the default Graphite theme: a dark rounded surface with a grey border, the connection and latency lines at the bottom and the options button at the top right" width="220"> |

| iPhone: customise the pad | iPhone: Midnight theme |
| --- | --- |
| <img src="docs/screenshots/iphone-customise.png" alt="Customise Pad sheet with a live preview, theme presets Graphite, Midnight, Forest, Sunset and Paper, and colour pickers for surface, border, touch circles and background" width="220"> | <img src="docs/screenshots/iphone-pad-midnight.png" alt="iPhone pad in the Midnight theme: a navy surface with a blue border, with the connection and latency lines turned off" width="220"> |

The iPhone screenshots come from the iOS Simulator.

| Folder | What it is |
| --- | --- |
| `TrackpadCore/` | Shared Swift package: protocol, encryption, pairing, gestures, pointer curve, reconnect schedule |
| `MacReceiver/` | Menu-bar receiver for macOS 14 or later |
| `iPhoneApp/` | iPhone app for iOS 17 or later |
| `.scratch/wireless-trackpad/issues/` | The MVP's tickets |

## Gestures (P0)

| On the phone | On the Mac |
| --- | --- |
| One-finger drag | Moves the pointer |
| Tap, double tap, triple tap | Click with click count 1, 2, 3, fired on lift (under 8 pt moved, under 250 ms) |
| Two-finger tap | Right click |
| Two-finger drag | Scrolls in pixels, following the Mac's natural-scrolling setting |

Touches that start within 20 pt of the screen edge are ignored, so iOS edge
swipes do not turn into pointer moves. The pad draws its touch surface exactly
inside that margin.

## Customising the pad

On the pad, open the options button and choose Customise Pad…. Pick one of
the themes (Graphite, Midnight, Forest, Sunset, Paper), or set the surface,
border, touch-circle and background colours, the corner radius and the border
width yourself. Switches turn the circles under your fingers and the
connection and latency lines on or off. Changes apply at once and are kept
across launches; Reset to Default restores Graphite.

## Protocol

- The Mac shows a QR code holding the protocol version, its name, address and
  port, its X25519 public key and a one-time 16-byte token valid for 120 s.
- The phone answers with its own public key and an HMAC of the token. The Mac
  asks the person to Allow, then stores the phone's key.
- Every connection runs a fresh X25519 handshake that mixes ephemeral and
  static keys; HKDF-SHA256 derives one ChaChaPoly key per direction.
- Data datagram: type (1 B), session id (4 B), counter (8 B, also the nonce),
  ciphertext, 16 B tag. The Mac keeps a 64-packet replay window.
- Each input packet carries the held buttons and the last 3 moves, scrolls and
  clicks, so one lost packet loses nothing. The Mac releases held buttons after
  500 ms without packets.
- The phone pings once a second and shows round-trip p50, p95 and p99.
- A phone that is not paired gets no reply at all.
- After sleep or a network change the phone retries every second for up to
  5 s, Bonjour (`_wtrackpad._udp`) first and the QR's address second, then
  offers Retry.

The protocol is home-made and has not had an outside security review. Have it
reviewed before anyone else relies on it.

## Measured so far

On one home Wi-Fi network with an iPhone 17 and a MacBook Air:

- The phone's ping round trip: p50 about 13 ms, p95 86-93 ms.
- A separate latency spike measured touch to cursor at p50 24 ms and p95
  60 ms. The p95 misses the 40 ms target because of Wi-Fi stalls of up to
  about 100 ms; the Mac's own handling stays under 1 ms.
- The app adds no smoothing. Each packet repeats the last three samples, so
  after a stall the pointer catches up instead of losing the movement.

## Running it

- Mac: `MacReceiver/scripts/make-app.sh` builds `MacReceiver/build/Wireless Trackpad.app`.
  Open it, then use Grant Access… in its menu to allow it under Privacy &
  Security, Accessibility. Each rebuild gets a new ad-hoc signature, so
  macOS stops honouring the grant: remove the old entry with the minus button
  and grant again. Pointer moves may still work without the grant; clicks and
  scrolls do not. Show QR Code… in the menu opens the pairing window with a
  fresh one-time code and its countdown; `--show-pairing` opens that window at
  launch. `--name NAME` shows and advertises NAME instead of the computer's name. If the macOS firewall is on, allow the app to
  accept incoming connections, or the phone's packets never arrive.
- iPhone: open `iPhoneApp/Trackpad.xcodeproj`, choose your team under Signing,
  and run on the phone. On first install, trust the developer under Settings,
  General, VPN & Device Management.
- Both print diagnostic lines to stdout: the receiver with `--log-actions`
  prints every pointer action; the phone prints `LINK`, `PAIR`, `STATE` and
  `LATENCY` lines when started with `xcrun devicectl device process launch --console`.

## Tests

```sh
swift test --package-path TrackpadCore
swift test --package-path MacReceiver
xcodebuild -project iPhoneApp/Trackpad.xcodeproj -scheme Trackpad \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:TrackpadTests test
```

The UI tests in `TrackpadUITests` drive the Simulator app against a dry-run
receiver started with `--dry-run --auto-approve --print-invite --invite-host 127.0.0.1`;
pass its invite URL as `TEST_RUNNER_TRACKPAD_INVITE`. The invite works once, so
the theme test reuses the Mac the pairing test stored earlier in the same run.

## License

Noncommercial. Anyone may use the app for personal use, research, study, hobby
projects and use by charities, schools and public bodies. Using it for commercial
advantage or monetary compensation, including earning money from it or charging
for it, is not allowed. See [LICENSE](LICENSE).
