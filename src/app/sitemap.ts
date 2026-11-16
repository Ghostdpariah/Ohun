import type { MetadataRoute } from "next";
import { metadataBase } from "@/lib/site";

/**
 * Only the pages that may be indexed: the landing page, /terms and /privacy.
 * Nothing signed-in, no /join link and no /invite is ever listed.
 *
 * NOTE: `/` has no page of its own today. It redirects (to /feed, and for a
 * signed-out visitor on to /signup, which is noindex), so a search engine will
 * follow it and index nothing until `/` serves a real landing page. It is listed
 * because it is the address a landing page will have; /terms and /privacy are
 * real pages and index now.
 */
export default function sitemap(): MetadataRoute.Sitemap {
  const base = metadataBase().origin;

  return ["/", "/terms", "/privacy"].map((path) => ({
    url: path === "/" ? base : `${base}${path}`,
  }));
}
