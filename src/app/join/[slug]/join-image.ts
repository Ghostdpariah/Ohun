import "server-only";

import { joinPreviewForSlug } from "@/lib/og/join-lookup";
import { renderJoinImage } from "@/lib/og/render";

/**
 * The /join/[slug] link preview, for both the Open Graph and the X image.
 *
 * What it may say, and why it never touches the database for a write, is in
 * src/lib/og/join-lookup.ts. A closed, full or unknown link, a malformed slug, a
 * database error and an address that has used up its misses all get the site's own
 * picture.
 */
export async function joinImage(rawSlug: string) {
  return renderJoinImage(await joinPreviewForSlug(rawSlug));
}
