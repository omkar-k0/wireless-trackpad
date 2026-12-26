import { GestureReader, defaultSettings } from "./gestures.js";

// The gesture reader works in the drawn pad's CSS pixels. A CSS pixel is about
// a point on an iPhone, so the tap slop and multi-tap distance stay in points:
// finger jitter is the same size however small the drawing is. Scaling them to
// the 390 pt wide phone the pad stands for would shrink the tap slop to 2 or 3
// pixels, and taps on a touch screen would turn into drags. Only the edge
// margin scales, so it keeps the same share of the drawn phone as on a real one.
const PHONE_WIDTH = 390;
// Dragging across the whole pad width moves the pointer across 70% of the
// drawn screen; the Mac app's pointer curve is not imitated.
const REACH = 0.7;

const TAP_CAPTIONS = {
  1: ["Tap", "Click"],
  2: ["Double tap", "Double click"],
  3: ["Triple tap", "Triple click"],
};

export function startDemo(root) {
  const pad = root.querySelector(".demo-pad");
  const display = root.querySelector(".mac-display");
  const pointer = root.querySelector(".mac-pointer");
  const ripple = root.querySelector(".mac-ripple");
  const menu = root.querySelector(".mac-menu");
  const scroller = root.querySelector(".mac-scroll");
  const caption = root.querySelector(".demo-caption");
  const hint = root.querySelector(".pad-hint");

  const reader = new GestureReader(1, 1);
  const fitReader = () => {
    const { width, height } = pad.getBoundingClientRect();
    reader.bounds = { width, height };
    reader.settings = { ...defaultSettings, edgeMargin: (defaultSettings.edgeMargin * width) / PHONE_WIDTH };
  };
  const pos = { x: 0, y: 0 };
  const dots = new Map();
  let lastCaption = "";

  const place = () => {
    const w = display.clientWidth, h = display.clientHeight;
    pos.x = Math.min(Math.max(pos.x, 0), w - 4);
    pos.y = Math.min(Math.max(pos.y, 0), h - 4);
    pointer.style.transform = `translate(${pos.x}px, ${pos.y}px)`;
  };
  pos.x = display.clientWidth * 0.55;
  pos.y = display.clientHeight * 0.5;
  place();

  const say = (gesture, action) => {
    const text = `${gesture} · ${action}`;
    if (text === lastCaption) return;
    lastCaption = text;
    caption.replaceChildren(Object.assign(document.createElement("b"), { textContent: gesture }), ` → ${action}`);
  };

  const flash = (count) => {
    ripple.style.transform = `translate(${pos.x}px, ${pos.y}px)`;
    ripple.classList.remove("on");
    void ripple.offsetWidth; // restart the CSS animation
    ripple.classList.add("on");
  };

  const apply = (gestures) => {
    hint.hidden = true;
    for (const g of gestures) {
      menu.hidden = !(g.kind === "click" && g.button === "right");
      if (g.kind === "move") {
        const gain = (display.clientWidth * REACH) / reader.bounds.width;
        pos.x += g.dx * gain;
        pos.y += g.dy * gain;
        place();
        say("One-finger drag", "Moves the pointer");
      } else if (g.kind === "scroll") {
        // Natural scrolling: the content follows the fingers.
        scroller.scrollTop -= g.dy * (display.clientHeight / reader.bounds.height) * 2;
        say("Two-finger drag", "Scrolls");
      } else if (g.kind === "click" && g.button === "right") {
        // Like macOS, the menu opens to the left or upward where it would
        // pass the screen's edge, since the drawn display hides overflow.
        const w = display.clientWidth, h = display.clientHeight;
        const mw = menu.offsetWidth, mh = menu.offsetHeight;
        const x = pos.x + 6 + mw > w ? pos.x - mw : pos.x + 6;
        const y = pos.y + 6 + mh > h ? pos.y - mh : pos.y + 6;
        menu.style.transform = `translate(${Math.max(x, 0)}px, ${Math.max(y, 0)}px)`;
        say("Two-finger tap", "Right click");
      } else if (g.kind === "click") {
        flash(g.count);
        say(...TAP_CAPTIONS[g.count]);
      }
    }
  };

  const feed = (e, phase) => {
    const r = pad.getBoundingClientRect();
    const x = e.clientX - r.left, y = e.clientY - r.top;
    apply(reader.feed({ id: e.pointerId, x, y, phase, t: e.timeStamp / 1000 }));
  };

  const showDot = (e) => {
    let dot = dots.get(e.pointerId);
    if (!dot) {
      dot = document.createElement("span");
      dot.className = "pad-dot";
      pad.append(dot);
      dots.set(e.pointerId, dot);
    }
    const r = pad.getBoundingClientRect();
    dot.style.transform = `translate(${e.clientX - r.left}px, ${e.clientY - r.top}px)`;
  };
  const dropDot = (e) => {
    dots.get(e.pointerId)?.remove();
    dots.delete(e.pointerId);
  };

  pad.addEventListener("pointerdown", (e) => {
    if (e.pointerType === "mouse" && e.button !== 0) return;
    e.preventDefault();
    pad.setPointerCapture(e.pointerId);
    if (dots.size === 0) fitReader();
    showDot(e);
    feed(e, "began");
  });
  pad.addEventListener("pointermove", (e) => {
    if (!dots.has(e.pointerId)) return;
    showDot(e);
    feed(e, "moved");
  });
  const lift = (phase) => (e) => {
    if (!dots.has(e.pointerId)) return;
    dropDot(e);
    feed(e, phase);
  };
  pad.addEventListener("pointerup", lift("ended"));
  pad.addEventListener("pointercancel", lift("cancelled"));

  // A mouse has no second finger: its wheel and right button stand in for the
  // two-finger gestures.
  pad.addEventListener("wheel", (e) => {
    e.preventDefault();
    fitReader();
    apply([{ kind: "scroll", dx: 0, dy: -e.deltaY / 2 }]);
  }, { passive: false });
  pad.addEventListener("contextmenu", (e) => {
    e.preventDefault();
    apply([{ kind: "click", button: "right", count: 1 }]);
  });

  new ResizeObserver(place).observe(display);
}
