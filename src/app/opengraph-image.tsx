import { CAMPUS_FULL, TAGLINE } from "@/lib/brand";
import { renderDefaultImage, OG_CONTENT_TYPE, OG_SIZE } from "@/lib/og/render";

/**
 * The picture a link to the site shows: wordmark, tagline, navy and gold. Every
 * route without an image of its own uses it, /signup included, which is where a
 * bare ohun.ng link ends up for somebody who is signed out.
 *
 * Made at build time and cached. It reads nothing from the database.
 */
export const alt = `Ohun: ${TAGLINE} ${CAMPUS_FULL}.`;
export const size = OG_SIZE;
export const contentType = OG_CONTENT_TYPE;

export default function Image() {
  return renderDefaultImage();
}
