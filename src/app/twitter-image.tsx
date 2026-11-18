import { CAMPUS_FULL, TAGLINE } from "@/lib/brand";
import { renderDefaultImage, OG_CONTENT_TYPE, OG_SIZE } from "@/lib/og/render";

/** The same picture for X's card (Next makes the two from separate files). */
export const alt = `Ohun: ${TAGLINE} ${CAMPUS_FULL}.`;
export const size = OG_SIZE;
export const contentType = OG_CONTENT_TYPE;

export default function Image() {
  return renderDefaultImage();
}
