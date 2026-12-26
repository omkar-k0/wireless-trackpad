// The same touch traces as TrackpadCore's GestureTests, so the pad demo and the
// iPhone app agree on every gesture.
import { beforeEach, describe, test } from "node:test";
import assert from "node:assert/strict";
import { GestureReader } from "../assets/gestures.js";

const s = (id, x, y, phase, t) => ({ id, x, y, phase, t });
const move = (dx, dy) => ({ kind: "move", dx, dy });
const scroll = (dx, dy) => ({ kind: "scroll", dx, dy });
const click = (count) => ({ kind: "click", button: "left", count });
const rightClick = { kind: "click", button: "right", count: 1 };

describe("the pad demo's gesture reader", () => {
  let g;
  const feed = (samples) => samples.flatMap((x) => g.feed(x));
  const tap = ({ id = 1, x = 200, y = 400, at, hold = 0.08 }) =>
    feed([s(id, x, y, "began", at), s(id, x + 1, y, "moved", at + hold / 2), s(id, x + 1, y, "ended", at + hold)]);

  beforeEach(() => { g = new GestureReader(390, 844); });

  test("a one-finger drag moves and does not click", () => {
    assert.deepEqual(feed([s(1, 100, 100, "began", 0), s(1, 104, 103, "moved", 0.008),
      s(1, 110, 103, "moved", 0.016), s(1, 110, 103, "ended", 0.1)]), [move(4, 3), move(6, 0)]);
  });

  test("tap, double tap and triple tap click on lift, then start over", () => {
    assert.deepEqual(tap({ at: 0 }).at(-1), click(1));
    assert.deepEqual(tap({ at: 0.3 }).at(-1), click(2));
    assert.deepEqual(tap({ at: 0.6 }).at(-1), click(3));
    assert.deepEqual(tap({ at: 0.9 }).at(-1), click(1));
  });

  test("a slow or far second tap is a single click", () => {
    tap({ at: 0 });
    assert.deepEqual(tap({ at: 1.0 }).at(-1), click(1));
    assert.deepEqual(tap({ x: 300, at: 1.2 }).at(-1), click(1));
  });

  test("a long press or a touch that moved 8 points does not click", () => {
    assert.ok(!tap({ at: 0, hold: 0.3 }).some((x) => x.kind === "click"));
    assert.deepEqual(feed([s(1, 100, 100, "began", 5), s(1, 109, 100, "moved", 5.05), s(1, 109, 100, "ended", 5.1)]), [move(9, 0)]);
  });

  test("a two-finger tap right-clicks", () => {
    assert.deepEqual(feed([s(1, 150, 400, "began", 0), s(2, 210, 400, "began", 0.02),
      s(1, 150, 400, "ended", 0.1), s(2, 210, 400, "ended", 0.12)]), [rightClick]);
  });

  test("a two-finger drag scrolls by the midpoint and never moves the pointer", () => {
    assert.deepEqual(feed([s(1, 150, 400, "began", 0), s(2, 210, 400, "began", 0.01),
      s(1, 150, 410, "moved", 0.02), s(2, 210, 410, "moved", 0.02),
      s(1, 150, 430, "moved", 0.03), s(2, 210, 430, "moved", 0.03),
      s(1, 150, 430, "ended", 0.2), s(2, 220, 440, "moved", 0.21), s(2, 220, 440, "ended", 0.22)]),
    [scroll(0, 5), scroll(0, 5), scroll(0, 10), scroll(0, 10)]);
  });

  test("touches starting in the edge margin are ignored", () => {
    assert.deepEqual(feed([s(1, 10, 400, "began", 0), s(1, 60, 400, "moved", 0.02), s(1, 60, 400, "ended", 0.05)]), []);
    assert.deepEqual(tap({ x: 200, y: 830, at: 1 }), []);
    assert.deepEqual(tap({ x: 21, y: 21, at: 2 }).at(-1), click(1));
  });

  test("three fingers do nothing", () => {
    assert.deepEqual(feed([s(1, 100, 400, "began", 0), s(2, 150, 400, "began", 0.01), s(3, 200, 400, "began", 0.02),
      s(1, 100, 420, "moved", 0.03), s(1, 100, 420, "ended", 0.05), s(2, 150, 400, "ended", 0.05),
      s(3, 200, 400, "ended", 0.05)]), []);
  });

  test("a cancelled touch does not click", () => {
    assert.deepEqual(feed([s(1, 200, 400, "began", 0), s(1, 200, 400, "cancelled", 0.05)]), []);
  });
});

describe("the gesture reader on a small drawn pad", () => {
  // The demo's pad is about 122 x 264 CSS pixels on a desktop: tap slop and
  // multi-tap distance stay at their point values, the edge margin shrinks.
  const g = new GestureReader(122, 264, { edgeMargin: 6 });
  const feed = (samples) => samples.flatMap((x) => g.feed(x));

  test("a tap with a few pixels of jitter still clicks, and a second one double-clicks", () => {
    assert.deepEqual(feed([s(1, 60, 130, "began", 0), s(1, 65, 133, "moved", 0.05), s(1, 64, 132, "ended", 0.1)]).at(-1),
      click(1));
    assert.deepEqual(feed([s(1, 80, 140, "began", 0.3), s(1, 84, 143, "moved", 0.35), s(1, 84, 143, "ended", 0.4)]).at(-1),
      click(2));
  });

  test("the edge margin passed in replaces the default", () => {
    assert.deepEqual(feed([s(1, 10, 130, "began", 5), s(1, 10, 130, "ended", 5.1)]), [click(1)]);
    assert.deepEqual(feed([s(1, 4, 130, "began", 6), s(1, 4, 130, "ended", 6.1)]), []);
  });
});
