# 02: Mac menu-bar receiver pairs and moves the cursor

**What to build:** A menu-bar app on the Mac that shows a QR code, listens on UDP, asks the person to Allow a new phone, remembers it, and moves the cursor for MOVE frames. A loopback sender proves it end to end without a phone.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] The menu shows a QR code holding version, port, address, the Mac's public key and a one-time token valid 120 s
- [ ] A new phone is stored only after the person clicks Allow; a stored phone can be revoked from the menu
- [ ] Unpaired senders get no reply
- [ ] A loopback sender's MOVE frames reach the pointer injector
- [ ] The menu says when Accessibility is not granted
