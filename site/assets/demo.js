import { GestureReader } from "./gestures.js";

// The drawn pad stands for a 390 x 844 pt iPhone screen. Pointer positions are
// converted to those points before they reach the gesture reader, so its tap
// slop and edge margin mean the same distances as on a real phone.
const PHONE = { width: 390, height: 844 };
// Dragging across the whole pad width moves the pointer across 70% of the
// drawn screen; the real app's pointer curve is not imitated.
const REACH = 0.7;

const NAMES = {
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

  const reader = new GestureReader(PHONE.width, PHONE.height);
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
    ripple.dataset.count = String(count);
    ripple.classList.remove("on");
    void ripple.offsetWidth; // restart the CSS animation
    ripple.classList.add("on");
  };

  const apply = (gestures) => {
    for (const g of gestures) {
      if (g.kind === "move") {
        const gain = (display.clientWidth * REACH) / PHONE.width;
        pos.x += g.dx * gain;
        pos.y += g.dy * gain;
        place();
        menu.hidden = true;
        say("One-finger drag", "Moves the pointer");
      } else if (g.kind === "scroll") {
        // Natural scrolling: the content follows the fingers.
        scroller.scrollTop -= g.dy * (display.clientHeight / PHONE.height) * 2;
        menu.hidden = true;
        say("Two-finger drag", "Scrolls");
      } else if (g.kind === "click" && g.button === "right") {
        menu.style.transform = `translate(${pos.x + 6}px, ${pos.y + 6}px)`;
        menu.hidden = false;
        say("Two-finger tap", "Right click");
      } else if (g.kind === "click") {
        menu.hidden = true;
        flash(g.count);
        say(...NAMES[g.count]);
      }
    }
  };

  const toPhone = (e) => {
    const r = pad.getBoundingClientRect();
    return {
      x: ((e.clientX - r.left) / r.width) * PHONE.width,
      y: ((e.clientY - r.top) / r.height) * PHONE.height,
    };
  };

  const feed = (e, phase) => {
    const { x, y } = toPhone(e);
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
    hint.hidden = true;
    showDot(e);
    feed(e, "began");
  });
  pad.addEventListener("pointermove", (e) => {
    if (!dots.has(e.pointerId)) return;
    showDot(e);
    feed(e, "moved");
  });
  pad.addEventListener("pointerup", (e) => {
    if (!dots.has(e.pointerId)) return;
    dropDot(e);
    feed(e, "ended");
  });
  pad.addEventListener("pointercancel", (e) => {
    if (!dots.has(e.pointerId)) return;
    dropDot(e);
    feed(e, "cancelled");
  });

  // A mouse has no second finger: its wheel and right button stand in for the
  // two-finger gestures.
  pad.addEventListener("wheel", (e) => {
    e.preventDefault();
    hint.hidden = true;
    apply([{ kind: "scroll", dx: 0, dy: -e.deltaY / 2 }]);
  }, { passive: false });
  pad.addEventListener("contextmenu", (e) => {
    e.preventDefault();
    hint.hidden = true;
    apply([{ kind: "click", button: "right", count: 1 }]);
  });

  new ResizeObserver(place).observe(display);
}
