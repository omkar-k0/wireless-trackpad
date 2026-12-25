# 06: Lost packets and reconnect

**What to build:** Every packet carries full button state and the last 3 moves; the Mac releases held buttons after 500 ms of silence. The phone finds the Mac by Bonjour, falls back to the QR's address and port, and retries every 1 s for up to 5 s after sleep or a network change, then offers a manual retry.

**Blocked by:** 02, 03

**Status:** ready-for-agent

- [ ] A lost MOVE is recovered from the next packet's history without double-counting
- [ ] A held button is released 500 ms after the last packet
- [ ] After the Mac or phone wakes, the phone reconnects within 5 s or shows a retry button
