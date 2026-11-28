#!/usr/bin/env node
/**
 * Fails when the source contains one of the four mistakes that work in Chrome on a
 * laptop and break on an iPhone. Each one has already cost a real bug; the reasons are
 * in docs/SECURITY.md, lesson 12.
 *
 *   FIELD_SIZE      A text field under 16 px. iOS Safari zooms the whole page in when
 *                   such a field takes focus, and does not zoom back out.
 *   WEBP_CANVAS     canvas.toBlob / toDataURL asked for "image/webp" outside
 *                   src/lib/images/webp.ts. Safari cannot encode WebP from a canvas and
 *                   hands back a PNG; that file is the one place that deals with it.
 *   IMAGE_BITMAP    createImageBitmap(). Safari is not reliable about a photo's rotation
 *                   tag through it. Open the file as an <img> (openImage in the same file).
 *   LINK_TO_ENDPOINT  A next/link <Link> to /api/ or /auth/. A production build prefetches
 *                   it, which is a real GET: a sign-out link signed people out on their own.
 *                   Use a plain <a>.
 *
 * It reads src/ and nothing else, and talks to nothing. Run by hand with
 * `npm run check:phone`, and automatically before `npm run build` (the `prebuild` script).
 */

import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const ROOT = process.argv[2] ?? "src";

/** The one file allowed to ask a canvas for WebP and to mention createImageBitmap. */
const IMAGE_MODULE = "src/lib/images/webp.ts";

function sourceFiles(dir, found = []) {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) sourceFiles(path, found);
    else if (/\.(ts|tsx)$/.test(path)) found.push(path);
  }
  return found;
}

function lineOf(text, index) {
  return text.slice(0, index).split("\n").length;
}

/** Pixels for a Tailwind size class on a text control, or null when it sets none. */
function smallestFontPx(tag) {
  const sizes = [];

  for (const match of tag.matchAll(/\btext-(sm|xs)\b/g)) {
    sizes.push(match[1] === "sm" ? 14 : 12);
  }

  for (const match of tag.matchAll(/\btext-\[(\d+(?:\.\d+)?)(px|rem)\]/g)) {
    sizes.push(match[2] === "rem" ? Number(match[1]) * 16 : Number(match[1]));
  }

  return sizes.length ? Math.min(...sizes) : null;
}

const NOT_TEXT = /type=["'](checkbox|radio|hidden|file|range|submit|button|image|color)["']/;
const problems = [];
let checked = 0;

for (const file of sourceFiles(ROOT)) {
  checked += 1;

  // "=>" would end a tag early in the patterns below. Same length, so line numbers hold.
  const text = readFileSync(file, "utf8").replace(/=>/g, "=_");
  const isImageModule = file.replaceAll("\\", "/").endsWith(IMAGE_MODULE);

  for (const match of text.matchAll(/<(input|textarea|select|Input)\b[\s\S]*?\/?>/g)) {
    if (NOT_TEXT.test(match[0])) continue;

    const px = smallestFontPx(match[0]);
    if (px !== null && px < 16) {
      problems.push(
        `${file}:${lineOf(text, match.index)}  FIELD_SIZE  a text field at ${px}px. Use text-base (16px).`,
      );
    }
  }

  if (!isImageModule) {
    for (const match of text.matchAll(/(toBlob|toDataURL)\([^)]*image\/webp/g)) {
      problems.push(
        `${file}:${lineOf(text, match.index)}  WEBP_CANVAS  ${match[1]} asked for image/webp. Use encodeWebp() from src/lib/images/webp.ts.`,
      );
    }

    for (const match of text.matchAll(/\bcreateImageBitmap\(/g)) {
      problems.push(
        `${file}:${lineOf(text, match.index)}  IMAGE_BITMAP  createImageBitmap(). Use openImage() from src/lib/images/webp.ts.`,
      );
    }
  }

  for (const match of text.matchAll(/<Link\b[^>]*?href=\{?["'`]\/(api|auth)\//g)) {
    problems.push(
      `${file}:${lineOf(text, match.index)}  LINK_TO_ENDPOINT  a <Link> to /${match[1]}/. Use a plain <a>: a build prefetches a <Link>.`,
    );
  }
}

if (problems.length > 0) {
  console.error(`Phone rules broken (${problems.length}). Why: docs/SECURITY.md, lesson 12.\n`);
  for (const problem of problems) console.error(`  ${problem}`);
  process.exit(1);
}

console.log(`Phone rules: ok (${checked} files checked).`);
