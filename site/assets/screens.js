// The iPhone screens switcher: one screen at a time, chosen by its thumbnail.
// Without the script every screen shows in a row, so nothing here adds content.
export function startScreens(root) {
  const buttons = [...root.querySelectorAll(".screens-thumbs button")];
  const show = (chosen) => {
    for (const b of buttons) {
      const on = b === chosen;
      b.setAttribute("aria-pressed", String(on));
      document.getElementById(b.getAttribute("aria-controls")).hidden = !on;
    }
  };
  for (const b of buttons) b.addEventListener("click", () => show(b));
  show(buttons.find((b) => b.getAttribute("aria-pressed") === "true") ?? buttons[0]);
}
