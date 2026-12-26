import { createHash } from "node:crypto";
import { existsSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { after, before, describe, test } from "node:test";
import assert from "node:assert/strict";
import { build, headings, textOf } from "./build.mjs";

describe("the built project page", () => {
  let site, html, text;
  before(() => {
    site = build();
    assert.equal(site.status, 0, site.stderr);
    html = site.read("index.html");
    text = textOf(html);
  });
  after(() => site.cleanup());

  test("leads with the promise and a download", () => {
    assert.deepEqual(headings(html, 1), ["Your iPhone is the trackpad."]);
    assert.match(html, /<a [^>]*class="button primary"[^>]*href="download\/Wireless-Trackpad.zip"[^>]*>[\s\S]*?Download for Mac/);
    assert.match(text, /macOS 14 or later/);
  });

  test("offers the pad demo, with the gestures table for visitors without JavaScript", () => {
    assert.ok(headings(html, 2).includes("Try the pad"));
    assert.match(html, /<figure class="demo [^"]*js-only"/);
    assert.match(text, /It is not connected to any Mac/);
    const table = html.match(/<div class="gestures-fallback">([\s\S]*?)<\/div>/)[1];
    for (const row of ["One-finger drag Moves the pointer", "Tap, double tap, triple tap Click, double click, triple click",
      "Two-finger tap Right click", "Two-finger drag Scrolls"]) {
      assert.match(textOf(table), new RegExp(row));
    }
    assert.match(html, /href="#try"/);
    assert.match(html, /id="try"/);
  });

  test("shows the Mac pairing window beside the steps and every iPhone screen", () => {
    assert.ok(headings(html, 2).includes("How it works"));
    const shots = ["mac-pairing-window", "iphone-scan", "iphone-pad", "iphone-customise", "iphone-pad-midnight"];
    for (const name of shots) {
      assert.ok(existsSync(join(site.dist, "screenshots", `${name}.png`)), name);
      assert.match(html, new RegExp(`<figure class="(?:mac-shot|screen)"[^>]*>\\s*<img src="screenshots/${name}\\.png"`), name);
    }
    // Without the script no screen may be hidden; the switcher hides them itself.
    assert.doesNotMatch(html, /<figure class="screen"[^>]*\bhidden\b/);
    assert.match(html, /<div class="screens-thumbs js-only"/);
    assert.match(text, /come from the iOS Simulator/);
    assert.match(text, /QR code holding its name, address, port, public key and a one-time token valid for two minutes/);
    assert.match(text, /answers with its own key/);
    assert.match(text, /sends small UDP packets/);
  });

  test("keeps the measured latency and why it misses the target", () => {
    assert.ok(headings(html, 2).includes("How fast is it?"));
    const values = [...html.matchAll(/<p class="stat-value">([^<]+)<\/p>/g)].map((m) => m[1]);
    assert.deepEqual(values, ["24 ms", "60 ms", "13 ms", "86–93 ms"]);
    assert.match(text, /Target was 40 ms/);
    assert.match(text, /Wi-Fi stalls of up to about 100 ms/);
    assert.match(text, /iPhone 17 and a MacBook Air/);
  });

  test("answers the common questions in disclosures that need no script", () => {
    assert.ok(headings(html, 2).includes("Questions"));
    const questions = [...html.matchAll(/<details name="faq">\s*<summary>([^<]+)<\/summary>/g)].map((m) => m[1]);
    assert.deepEqual(questions, ["Is it secure?", "Why does macOS say it can't check the app?", "Why does it need Accessibility?",
      "Is the iPhone app on the App Store?", "Does it work away from home Wi-Fi?", "How fast is it?",
      "Can I use it at work?", "Is it open source?"]);
    const secure = html.match(/<summary>Is it secure\?<\/summary>([\s\S]*?)<\/details>/)[1];
    assert.match(textOf(secure), /has not had an outside security review/);
  });

  test("closes with a second download and every install and pairing step", () => {
    assert.ok(headings(html, 2).includes("Try Wireless Trackpad"));
    const downloads = [...html.matchAll(/<a class="button primary" href="download\/Wireless-Trackpad\.zip" download>/g)];
    assert.equal(downloads.length, 2);
    for (const fact of [/drag Wireless Trackpad to Applications/, /Open Anyway beside Wireless Trackpad/,
      /Grant Access… from the hand icon/, /Privacy & Security, Accessibility/, /macOS firewall is on/,
      /not on the App Store/, /iOS 17 or later/, /point it at the code/, /Click Allow on the Mac/]) {
      assert.match(text, fact);
    }
  });

  test("serves the zip whose size and SHA-256 it prints", () => {
    const zip = readFileSync(join(site.dist, "download", "Wireless-Trackpad.zip"));
    const sha = createHash("sha256").update(zip).digest("hex");
    const size = `${(zip.length / 1e6).toFixed(1)} MB`;
    assert.match(text, new RegExp(`SHA-256 ${sha}`));
    assert.match(text, new RegExp(`${size.replace(".", "\\.")} zip`));
    for (const m of html.matchAll(/href="([^"]*\.zip)"/g)) {
      assert.equal(m[1], "download/Wireless-Trackpad.zip");
    }
  });

  test("ships every file the page, its styles and its scripts name", () => {
    const refs = [...html.matchAll(/(?:src|href)="([^"#:?]+)"/g)].map((m) => m[1]);
    const css = site.read("style.css");
    refs.push(...[...css.matchAll(/url\("?([^")]+)"?\)/g)].map((m) => m[1]));
    for (const ref of refs) {
      assert.ok(existsSync(join(site.dist, ref)) && statSync(join(site.dist, ref)).isFile(), `missing ${ref}`);
    }
    for (const m of html.matchAll(/<script [^>]*src="([^"]+)"/g)) {
      const js = site.read(m[1]);
      const dir = m[1].includes("/") ? m[1].slice(0, m[1].lastIndexOf("/") + 1) : "";
      for (const imp of js.matchAll(/from\s+"(\.\/[^"]+)"/g)) {
        assert.ok(existsSync(join(site.dist, dir, imp[1])), `missing import ${imp[1]} of ${m[1]}`);
      }
    }
  });

  test("loads nothing from other sites", () => {
    assert.match(html, /<meta http-equiv="Content-Security-Policy" content="default-src 'none';[^"]*">/);
    const csp = html.match(/http-equiv="Content-Security-Policy" content="([^"]+)"/)[1];
    assert.doesNotMatch(csp, /https?:|\*/);
    const loads = [
      ...[...html.matchAll(/<(?:img|script|source|iframe|video|audio)\b[^>]*\bsrc="([^"]+)"/g)].map((m) => m[1]),
      ...[...html.matchAll(/<link\b[^>]*\bhref="([^"]+)"/g)].map((m) => m[1]),
      ...[...site.read("style.css").matchAll(/url\(([^)]+)\)/g)].map((m) => m[1]),
    ];
    assert.ok(loads.length > 0);
    for (const url of loads) assert.doesNotMatch(url, /^["']?(?:[a-z]+:)?\/\//i, url);
  });

  test("ships the heading font as WOFF2 with its licence", () => {
    const font = readFileSync(join(site.dist, "assets", "fonts", "rubik-800.woff2"));
    assert.equal(font.subarray(0, 4).toString("latin1"), "wOF2");
    assert.match(site.read("assets/fonts/Rubik-OFL.txt"), /SIL Open Font License/);
  });

  test("names the licence and links back to the top", () => {
    assert.match(text, /PolyForm Noncommercial 1\.0\.0/);
    assert.match(html, /href="#top"[^>]*>[^<]*Back to top/);
  });
});

describe("the build guard", () => {
  const expectFailure = (mutate, named) => {
    const site = build(mutate);
    try {
      assert.notEqual(site.status, 0);
      assert.match(site.stderr, named);
    } finally {
      site.cleanup();
    }
  };
  const edit = (path, from, to) => writeFileSync(path, readFileSync(path, "utf8").replace(from, to));

  test("fails when the page names a file the build does not ship", () => {
    expectFailure((dir) => edit(join(dir, "index.html"), "</main>", '<img src="assets/missing.svg" alt=""></main>'), /assets\/missing\.svg/);
  });

  test("fails when the styles name a file the build does not ship", () => {
    expectFailure((dir) => edit(join(dir, "style.css"), "rubik-800.woff2", "gone.woff2"), /gone\.woff2/);
  });

  test("fails when a script imports a file the build does not ship", () => {
    expectFailure((dir) => edit(join(dir, "assets", "app.js"), "./screens.js", "./nowhere.js"), /nowhere\.js/);
  });
});
