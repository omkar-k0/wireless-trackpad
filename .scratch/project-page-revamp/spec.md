# Spec: project page revamp

**Status:** ready-for-agent

## Problem Statement

The project page explains Wireless Trackpad in a dense, dark, developer-style
layout: a centred title, a row of five small screenshots, four text cards, a
table and two columns of install steps. A visitor has to read a lot before they
understand what the product does or feel like trying it, and nothing on the page
lets them get a sense of using the pad. The page works, but it does not invite
anyone in.

## Solution

Rebuild the project page in the spirit of comilla.app, keeping Wireless
Trackpad's own identity: a light, bold page with a pale sky-blue background,
navy ink and the app icon's blue as the one accent colour, heavy display
headings in a bundled open-licence font, and a short, plain voice.

From top to bottom the page has:

1. A slim header with the name, and links to How it works, FAQ and GitHub.
2. A hero with the headline "Your iPhone is the trackpad." ("trackpad" in the
   accent colour), one sentence on what it does, a dark Download for Mac button,
   a Try the pad link, the requirements line, and an original drawing of an
   iPhone with a pointer arrow and Wi-Fi waves in a bold cartoon line style.
3. A "Try the pad" section: a pad demo where dragging on a drawn phone moves a
   pointer on a drawn Mac screen, tapping clicks and two fingers scroll. Without
   JavaScript the gestures table shows in its place.
4. A "How it works" section with the Mac pairing window beside numbered steps,
   followed by the four iPhone screens in a switcher with thumbnails. Without
   JavaScript all five screenshots show.
5. A "How fast is it?" section with the four measured latency numbers and the
   missed 40 ms target, in plain words.
6. A "Questions" section that opens one answer at a time and works without
   JavaScript.
7. A closing "Try Wireless Trackpad" band with the download button, the zip's
   size and SHA-256, the Mac install steps and the pairing steps.
8. A footer with the licence and Back to top.

## User Stories

1. As a visitor, I want to understand in one sentence what Wireless Trackpad does, so that I know at once whether it is for me.
2. As a visitor, I want a clear Download for Mac button at the top, so that I can get the Mac app without reading the whole page.
3. As a visitor, I want to see the requirements (macOS 14 or later, Apple silicon and Intel, zip size, free for noncommercial use) beside the download, so that I know it will run on my Mac before I download it.
4. As a visitor, I want a friendly picture at the top that shows a phone moving a pointer, so that I grasp the idea before reading.
5. As a visitor, I want to drag on a drawn phone and see a pointer move on a drawn Mac screen, so that I get a feel for using the pad.
6. As a visitor, I want a tap on the drawn phone to show a click, and two or three quick taps to show a double or triple click, so that I learn the tap gestures.
7. As a visitor, I want a two-finger drag on the drawn phone to scroll the drawn Mac window, so that I learn how scrolling works.
8. As a visitor, I want a two-finger tap on the drawn phone to show a right click, so that I learn how to right-click.
9. As a visitor with a mouse, I want dragging, clicking, the scroll wheel and right-click on the drawn phone to act like the matching gestures, so that I can try the demo without a touch screen.
10. As a visitor, I want the demo to name the gesture I just made and what the Mac would do, so that I learn the gesture table by doing.
11. As a visitor using a keyboard or screen reader, I want the demo to be skippable and the gestures listed in text, so that I lose no information.
12. As a visitor with JavaScript turned off, I want the gestures table in place of the demo, so that I still learn every gesture.
13. As a visitor, I want the demo to be clearly a drawing, so that I do not think it is connected to my Mac.
14. As a visitor, I want to see the Mac pairing window beside the pairing steps, so that I know what I will see on my Mac.
15. As a visitor, I want to switch between the iPhone screens with thumbnails, so that I can look at each one large.
16. As a visitor without JavaScript, I want every screenshot visible, so that I miss none.
17. As a visitor, I want to read that the iPhone screenshots come from the iOS Simulator, so that I do not mistake their round-trip times for Wi-Fi numbers.
18. As a visitor, I want the measured latency (touch to cursor 24 ms median and 60 ms p95, ping 13 ms median and 86–93 ms p95) with the missed 40 ms target explained, so that I can judge whether it is fast enough.
19. As a visitor, I want to learn that each connection is encrypted and that the protocol has had no outside security review, so that I can decide how far to trust it.
20. As a visitor, I want to learn that lost packets lose no movement and that the phone reconnects after sleep, so that I trust it on ordinary Wi-Fi.
21. As a visitor, I want short answers to common questions (security, the macOS warning, Accessibility, the App Store, use away from home, speed, use at work, source code), so that I do not have to read the README.
22. As a visitor, I want each answer to open on its own without JavaScript, so that the list stays short until I need it.
23. As a visitor who scrolled to the end, I want a second download button with the size and SHA-256, so that I do not scroll back up.
24. As a visitor, I want the Mac install steps, including the Open Anyway step for an app that is not notarized and the Accessibility step, so that I can get past macOS's warnings.
25. As a visitor, I want to know the iPhone app is not on the App Store and how to build it, so that I am not surprised.
26. As a visitor, I want the pairing steps next to the install steps, so that I can finish setup in one place.
27. As a visitor, I want the SHA-256 of the zip printed on the page, so that I can check the file I received.
28. As a visitor, I want the licence named in plain words, so that I know I may use it at home and not for commercial work.
29. As a visitor on a phone, I want the page in one readable column with nothing cut off and no sideways scrolling, so that I can read it before trying it on my Mac.
30. As a visitor who prefers reduced motion, I want the page and demo without decorative animation, so that nothing moves that I did not move.
31. As a visitor, I want the page to load nothing from other sites, so that no one else learns that I visited.
32. As a visitor, I want a Back to top link at the end, so that I can return to the download quickly.
33. As the maintainer, I want the build to keep filling the zip's size and SHA-256 from the zip itself, so that the page cannot drift from the file it serves.
34. As the maintainer, I want the build to fail when the page links to a file it does not ship, including new fonts, scripts and pictures, so that a broken page never deploys.
35. As the maintainer, I want one test that builds the page and checks the result, so that I can change the page without fear.
36. As the maintainer, I want the pad demo's gesture rules tested, so that the demo keeps matching the app's real thresholds.
37. As the maintainer, I want the README screenshots to keep coming from the same files the page uses, so that I update one place.

## Implementation Decisions

- The project page stays static: hand-written HTML, CSS and one small script, assembled by the existing build script that Vercel runs. No framework, package manager or bundler.
- The build script copies the new assets (font, script, drawing) beside the page and keeps its two guards: an unfilled placeholder fails the build, and so does any link or picture the page names that the output does not contain.
- The screenshots stay in the documentation screenshots folder, shared with the README, and are copied in at build time as today.
- The page carries a Content-Security-Policy that allows only its own scripts, styles, fonts and images. It loads nothing from other sites, has no analytics and is English only.
- Fonts: one display font under the SIL Open Font Licence, cut down to the Latin characters the page uses and shipped as a single small WOFF2 file with its licence text beside it. Body text uses the system font. The display font differs from Comilla's.
- Colours: pale sky-blue page, white and lighter blue panels, navy ink, and the app icon's blue as the only accent. Light theme only.
- The hero drawing and the demo's phone and Mac screen are original inline or file SVG drawings in a bold cartoon line style.
- Progressive enhancement: without JavaScript the page shows the gestures table in place of the demo and all five screenshots; the script adds a class to the root element and the CSS reveals the demo and the switcher only then. The Questions section uses native disclosure elements and needs no script.
- The pad demo is split in two:
  - A **gesture reader**: a pure module with no DOM that receives pointer downs, moves and ups with their times and positions, and returns what the Mac app would do (move by an amount, click with a count, right click, scroll by an amount). It follows the iPhone app's gesture recognizer rule for rule, with the same settings: a tap moves under 8 pt and lifts within 250 ms and fires on lift; another tap within 500 ms and 30 pt raises the click count up to 3; two fingers moving together scroll by the movement of their midpoint; two fingers lifting as a tap right-click; touches that start within the edge margin are ignored.
  - A **demo view** that feeds pointer and wheel events from the drawn phone to the gesture reader and draws the result on the drawn Mac screen, with a short caption naming the gesture and the action.
- Mouse fallback in the demo: a mouse drag moves, a mouse click clicks, the wheel scrolls and the secondary button right-clicks.
- The screenshot switcher is a list of thumbnails that are buttons; choosing one shows that screen large. Without the script, the screens show as a row.
- Respect reduced motion: no decorative animation; the demo pointer only moves when the visitor moves it.
- The README's Project page and Tests sections name the site test, and its layout table lists the spec and the glossary; its other sections are unchanged.

## Testing Decisions

- Good tests here exercise what a visitor or Vercel gets: the built output folder and the page in it, and the gesture reader's answers to sequences of touches. They do not assert on CSS rules or markup details that a visitor cannot notice.
- Seams:
  1. **The built page**: the test runs the real build script into a temporary output and reads the result. It checks that each section is present by its heading, that the four latency numbers and the 40 ms target appear, that all five screenshots are linked and shipped, that the download link's file hashes to the SHA-256 printed on the page and its size matches, that no script, style, font or picture is loaded from another site, that the gestures table and all screenshots are in the markup for visitors without JavaScript, and that a page linking a missing file makes the build fail.
  2. **The gesture reader**: the test feeds it touch sequences and checks the actions it returns: drag, single, double and triple tap, a slow press that is not a tap, a tap that moved too far, two-finger scroll and two-finger tap.
- The tests use Node's built-in test runner, with no packages to install. Node is already needed by nothing else in the project; it is the smallest tool that can run the gesture reader as the browser does.
- Prior art: the build script's own guards, and the Mac app's package test script, which builds a real artefact and checks it.
- Beyond the automated tests, the result is checked by pictures of the built page in Chrome at desktop and phone widths, a drag in the demo in a real browser, and a capture with JavaScript turned off.

## Out of Scope

- Changing the Mac app, the iPhone app or the download zip.
- Renaming the iPhone app.
- A second language, analytics, a visitor counter or any third-party service.
- A dark theme.
- New screenshots or a recorded video of the real apps.
- Running the tests inside Vercel's build.

## Further Notes

- comilla.app is the inspiration for structure and tone only; its colours, mascot, font and words are not reused.
- The protocol has had no outside security review; the page keeps saying so.
