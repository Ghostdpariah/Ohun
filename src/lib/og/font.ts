/**
 * Plus Jakarta Sans for the link-preview images.
 *
 * next/font serves the font to pages as WOFF2, which the image renderer cannot
 * read (it takes TTF, OTF and WOFF), and the repository has no copy of the file.
 * So the renderer asks Google Fonts for the TTF, the pattern Next documents for
 * ImageResponse. This runs on the SERVER (at build for the default image, on
 * request for a join image), so nothing about a visitor reaches Google.
 *
 * It can fail (no network at build, Google slow), and a link preview must never
 * be the thing that breaks a build or a page, so a failure returns null and the
 * renderer uses its own bundled font: the image is a little less on-brand and
 * still correct. A failure is not remembered, so the next request tries again;
 * a success is kept for the life of the server instance.
 *
 * The weight is 800 (ExtraBold), which is what the wordmark and headings use.
 */
let cached: Promise<ArrayBuffer | null> | null = null;

async function fetchFont(): Promise<ArrayBuffer | null> {
  try {
    const css = await fetch(
      "https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@800",
      { signal: AbortSignal.timeout(4000) },
    ).then((response) => response.text());

    const url = css.match(
      /src: url\((.+?)\) format\('(?:opentype|truetype)'\)/,
    )?.[1];

    if (!url) return null;

    const font = await fetch(url, { signal: AbortSignal.timeout(4000) });
    return font.ok ? await font.arrayBuffer() : null;
  } catch {
    return null;
  }
}

export function loadBrandFont(): Promise<ArrayBuffer | null> {
  if (!cached) {
    cached = fetchFont().then((data) => {
      if (!data) cached = null;
      return data;
    });
  }

  return cached;
}
