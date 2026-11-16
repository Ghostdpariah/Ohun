// Regenerates the app icons from one drawing: a gold "O" ring on navy.
//
//   node scripts/make-icons.mjs
//
// Writes (relative to the repository root):
//   src/app/icon.svg              the favicon Next links as <link rel="icon">
//   src/app/favicon.ico           16, 32 and 48 px, for browsers that ignore the SVG
//   src/app/apple-icon.png        180 px, full bleed: iOS rounds it itself
//   public/icon-192.png           the manifest icons; "any" has rounded corners
//   public/icon-512.png
//   public/icon-maskable-512.png  full bleed, the mark inside the safe zone
//
// NAVY and GOLD repeat src/lib/brand.ts (this is plain JavaScript and cannot
// import it): change both together, then run this and commit the results. sharp
// comes with Next, so there is nothing to install.
import { mkdirSync, writeFileSync } from "node:fs";
import sharp from "sharp";

const NAVY = "#0b1630";
const GOLD = "#f5b82e";

// The mark: a ring, 312 of 512 across, drawn as a stroke. Outer radius 156 is
// inside the 205 px a maskable icon's safe zone allows.
const ring = `<circle cx="256" cy="256" r="124" fill="none" stroke="${GOLD}" stroke-width="64"/>`;

const svg = (rounded) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">` +
  `<rect width="512" height="512"${rounded ? ' rx="112"' : ""} fill="${NAVY}"/>` +
  ring +
  `</svg>`;

const png = (rounded, size) =>
  sharp(Buffer.from(svg(rounded)), { density: 384 })
    .resize(size, size)
    .png({ compressionLevel: 9 })
    .toBuffer();

// An .ico is a small header, one directory entry per image, then the images; a
// PNG may be stored as it is.
function ico(images) {
  const header = Buffer.alloc(6);
  header.writeUInt16LE(0, 0);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(images.length, 4);

  const entries = [];
  let offset = 6 + 16 * images.length;

  for (const { size, data } of images) {
    const e = Buffer.alloc(16);
    e.writeUInt8(size >= 256 ? 0 : size, 0);
    e.writeUInt8(size >= 256 ? 0 : size, 1);
    e.writeUInt8(0, 2);
    e.writeUInt8(0, 3);
    e.writeUInt16LE(1, 4);
    e.writeUInt16LE(32, 6);
    e.writeUInt32LE(data.length, 8);
    e.writeUInt32LE(offset, 12);
    entries.push(e);
    offset += data.length;
  }

  return Buffer.concat([header, ...entries, ...images.map((i) => i.data)]);
}

mkdirSync("public", { recursive: true });

writeFileSync("src/app/icon.svg", svg(true) + "\n");

writeFileSync(
  "src/app/favicon.ico",
  ico(
    await Promise.all(
      [16, 32, 48].map(async (size) => ({ size, data: await png(true, size) })),
    ),
  ),
);

writeFileSync("src/app/apple-icon.png", await png(false, 180));
writeFileSync("public/icon-192.png", await png(true, 192));
writeFileSync("public/icon-512.png", await png(true, 512));
writeFileSync("public/icon-maskable-512.png", await png(false, 512));

console.log("icons written");
