import { siteUrl } from "@/lib/env";

/**
 * The base every relative metadata URL (the Open Graph image, the canonical
 * addresses) is resolved against: NEXT_PUBLIC_SITE_URL, the only permitted source
 * of absolute URLs (src/lib/env.ts).
 *
 * siteUrl() throws in production when the variable is missing, which is right for
 * a link in an email and wrong for a page's metadata: metadata is worked out at
 * BUILD time for the static pages, and `npm run build` has to pass in a clean
 * clone with no environment. So a missing variable falls back to localhost here
 * and nowhere else; production sets the variable, and every email path still
 * throws without it.
 */
export function metadataBase(): URL {
  try {
    return new URL(siteUrl());
  } catch {
    return new URL("http://localhost:3000");
  }
}
