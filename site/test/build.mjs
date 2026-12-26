// Builds the project page the way Vercel does, but into a throwaway copy of
// the repository layout that build.sh expects (site/ beside docs/screenshots),
// so a test can break the page without touching the working copy.
import { spawnSync } from "node:child_process";
import { cpSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const siteDir = join(dirname(fileURLToPath(import.meta.url)), "..");
const repoDir = join(siteDir, "..");

export function build(mutate = () => {}) {
  const root = mkdtempSync(join(tmpdir(), "wt-site-"));
  cpSync(siteDir, join(root, "site"), {
    recursive: true,
    filter: (src) => !src.startsWith(join(siteDir, "dist")) && !src.startsWith(join(siteDir, "test")),
  });
  cpSync(join(repoDir, "docs", "screenshots"), join(root, "docs", "screenshots"), { recursive: true });
  mutate(join(root, "site"));
  const run = spawnSync("sh", [join(root, "site", "build.sh")], { encoding: "utf8" });
  const dist = join(root, "site", "dist");
  return {
    status: run.status,
    stdout: run.stdout,
    stderr: run.stderr,
    dist,
    read: (path) => readFileSync(join(dist, path), "utf8"),
    cleanup: () => rmSync(root, { recursive: true, force: true }),
  };
}

export function textOf(html) {
  return html
    .replace(/<script[\s\S]*?<\/script>/g, " ")
    .replace(/<style[\s\S]*?<\/style>/g, " ")
    .replace(/<[^>]+>/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&nbsp;/g, " ")
    .replace(/\s+/g, " ");
}

export function headings(html, level) {
  const re = new RegExp(`<h${level}[^>]*>([\\s\\S]*?)</h${level}>`, "g");
  return [...html.matchAll(re)].map((m) => textOf(m[1]).trim());
}
