# 01: Encrypted protocol core

**What to build:** A shared Swift package both apps use to talk: the QR pairing payload, the pairing proof, the per-connection X25519 handshake that derives one ChaChaPoly key per direction with HKDF, the datagram format (flags, session id, counter as nonce, encrypted frame, tag), the frames (MOVE with the last 3 samples, SCROLL, BUTTONS, PING, PONG, CLOSE) and the Mac's 64-packet replay window.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] A frame encoded on one side decodes to the same frame on the other side, for every frame kind
- [ ] A tampered, replayed or too-old datagram is rejected
- [ ] Two sides that run the handshake with fixed keys derive the expected keys (fixed vectors)
- [ ] A pairing proof made with the wrong token or after 120 s is refused
