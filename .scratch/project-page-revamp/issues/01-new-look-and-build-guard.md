# 01: New look, hero and build guard

**What to build:** The project page in its new light, bold look: header with How it works, FAQ and GitHub links, the hero with "Your iPhone is the trackpad.", the Download for Mac button, the requirements line and the original phone-and-pointer drawing, and the footer with the licence and Back to top. The bundled display font, the colours and the Content-Security-Policy are in place, the build ships every new asset, and the site test builds the page and checks it. The sections below the hero keep today's content, restyled, until their own tickets replace them.

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] The page uses a pale sky-blue background, navy ink and the app icon's blue as its only accent, light theme only
- [ ] Headings use one bundled SIL Open Font Licence display font, shipped with its licence, not Comilla's font
- [ ] The hero shows the headline with "trackpad" in the accent colour, one sentence, Download for Mac, Try the pad, the requirements line with the zip size, and the drawing
- [ ] The page loads nothing from other sites and declares a Content-Security-Policy allowing only its own files
- [ ] The build copies the font, script and drawing, still fills size and SHA-256 from the zip, and still fails on a missing file or unfilled placeholder
- [ ] A site test, run with Node's built-in runner, builds the page into a temporary folder and checks: headings present, download link hashes to the printed SHA-256 and size, no outside loads, a page naming a missing file fails the build
- [ ] One column at phone width with no sideways scrolling
