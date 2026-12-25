# 04: P0 gestures

**What to build:** Tap, double-tap and triple-tap click with clickCount 1, 2 and 3, fired on finger lift (under 8 pt moved, under 250 ms); a two-finger tap right-clicks; a two-finger drag scrolls in pixel units, following the Mac's natural-scroll setting.

**Blocked by:** 02, 03

**Status:** ready-for-agent

- [ ] Recorded touch traces produce the expected frames (move, click 1-3, right click, scroll)
- [ ] The Mac turns each frame into the matching pointer event
