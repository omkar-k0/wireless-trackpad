# Wireless Trackpad

Use an iPhone as a trackpad for a Mac over home Wi-Fi. The iPhone app sends
small encrypted UDP packets; a Mac menu-bar app turns them into pointer events.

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
swipes do not turn into pointer moves.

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

## Tests

```sh
swift test --package-path TrackpadCore
```
