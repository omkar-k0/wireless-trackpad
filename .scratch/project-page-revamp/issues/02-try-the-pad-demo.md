# 02: Try the pad demo

**What to build:** A "Try the pad" section where a visitor drags on a drawn phone and a pointer moves on a drawn Mac screen; a tap clicks, two or three quick taps double- and triple-click, two fingers scroll the drawn window and a two-finger tap right-clicks. A caption names the gesture and what the Mac would do. Mouse users drag, click, scroll the wheel and right-click instead. Without JavaScript the gestures table shows in its place.

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] A gesture reader with no DOM follows the iPhone app's gesture recognizer and its settings (8 pt tap slop, 250 ms tap, 500 ms and 30 pt multi-tap, edge margin)
- [ ] Tests feed the gesture reader drags, single, double and triple taps, a slow press, a tap that moved too far, a two-finger scroll and a two-finger tap, and check its answers
- [ ] Dragging in a real browser moves the drawn pointer and the caption names each gesture
- [ ] Without JavaScript the gestures table is shown and the demo is hidden; the site test checks the table is in the built page
- [ ] The demo moves only when the visitor moves it, and says it is a drawing not connected to any Mac
