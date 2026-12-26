import { startDemo } from "./demo.js";
import { startScreens } from "./screens.js";

// The page is complete without this script. With it, the root element gets the
// js class, which the styles use to swap static fallbacks for interactive parts.
document.documentElement.classList.add("js");

const demo = document.querySelector(".demo");
if (demo) startDemo(demo);
const screens = document.querySelector(".screens");
if (screens) startScreens(screens);
