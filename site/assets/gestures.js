// A line-for-line port of the iPhone app's GestureRecognizer
// (TrackpadCore/Sources/TrackpadCore/GestureRecognizer.swift), so the pad demo
// answers each touch the way the real pad does. Keep the two in step: the
// settings below are the app's defaults.
//
// Positions are pad points with y growing downward; times are seconds.
// feed() returns a list of gestures:
//   { kind: "move", dx, dy }
//   { kind: "scroll", dx, dy }   raw finger movement of the two-finger midpoint
//   { kind: "click", button: "left" | "right", count }

export const defaultSettings = Object.freeze({
  tapSlop: 8,
  tapMaxDuration: 0.25,
  multiTapInterval: 0.5,
  multiTapDistance: 30,
  edgeMargin: 20,
});

export class GestureReader {
  constructor(width, height, settings = {}) {
    this.bounds = { width, height };
    this.settings = { ...defaultSettings, ...settings };
    this.mode = "idle";
    this.touches = new Map();
    this.ignored = new Set();
    this.gestureStart = 0;
    this.travel = 0;
    this.maxFingers = 0;
    this.centroid = null;
    this.lastTap = null;
  }

  feed({ id, x, y, phase, t }) {
    switch (phase) {
      case "began": return this.#began(id, x, y, t);
      case "moved": return this.#moved(id, x, y);
      case "ended": return this.#lifted(id, x, y, t, false);
      case "cancelled": return this.#lifted(id, x, y, t, true);
      default: return [];
    }
  }

  #inMargin(x, y) {
    const m = this.settings.edgeMargin;
    return x < m || y < m || x > this.bounds.width - m || y > this.bounds.height - m;
  }

  #began(id, x, y, t) {
    if (this.touches.size === 0 && this.#inMargin(x, y)) { this.ignored.add(id); return []; }
    this.touches.set(id, { start: { x, y }, last: { x, y } });
    this.maxFingers = Math.max(this.maxFingers, this.touches.size);
    if (this.touches.size === 1) {
      this.mode = "one"; this.gestureStart = t; this.travel = 0;
    } else if (this.touches.size === 2) {
      this.mode = "two"; this.centroid = this.#currentCentroid();
    } else {
      this.mode = "ignored";
    }
    return [];
  }

  #moved(id, x, y) {
    const touch = this.touches.get(id);
    if (!touch) return [];
    const dx = x - touch.last.x, dy = y - touch.last.y;
    touch.last = { x, y };
    this.travel = Math.max(this.travel, Math.hypot(x - touch.start.x, y - touch.start.y));
    if (this.mode === "one") {
      return dx === 0 && dy === 0 ? [] : [{ kind: "move", dx, dy }];
    }
    if (this.mode === "two") {
      if (this.touches.size !== 2 || !this.centroid) return [];
      const old = this.centroid, c = this.#currentCentroid();
      this.centroid = c;
      const sx = c.x - old.x, sy = c.y - old.y;
      return sx === 0 && sy === 0 ? [] : [{ kind: "scroll", dx: sx, dy: sy }];
    }
    return [];
  }

  #lifted(id, x, y, t, cancelled) {
    if (this.ignored.delete(id)) return [];
    if (!this.touches.delete(id)) return [];
    if (this.touches.size === 1 && this.mode === "two") this.centroid = null;
    if (this.touches.size > 0) return [];

    const mode = this.mode, maxFingers = this.maxFingers;
    this.mode = "idle"; this.maxFingers = 0; this.centroid = null;
    const s = this.settings;
    const isTap = !cancelled && this.travel < s.tapSlop && t - this.gestureStart <= s.tapMaxDuration;
    if (!isTap) return [];
    if (mode === "one" && maxFingers === 1) {
      let count = 1;
      const last = this.lastTap;
      if (last && t - last.t <= s.multiTapInterval &&
          Math.hypot(x - last.x, y - last.y) <= s.multiTapDistance && last.count < 3) {
        count = last.count + 1;
      }
      this.lastTap = { t, x, y, count };
      return [{ kind: "click", button: "left", count }];
    }
    if (mode === "two" && maxFingers === 2) {
      this.lastTap = null;
      return [{ kind: "click", button: "right", count: 1 }];
    }
    return [];
  }

  #currentCentroid() {
    let sx = 0, sy = 0;
    for (const t of this.touches.values()) { sx += t.last.x; sy += t.last.y; }
    return { x: sx / this.touches.size, y: sy / this.touches.size };
  }
}
