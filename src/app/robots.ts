import type { MetadataRoute } from "next";
import { metadataBase } from "@/lib/site";

/**
 * robots.txt.
 *
 * Read this with the metadata next to it, because the two do different jobs.
 * THE WAY ONLY THREE PAGES GET INDEXED is the robots META tag: src/app/layout.tsx
 * says noindex for every page by default, and the landing page, /terms and
 * /privacy each say index. A page a crawler cannot fetch cannot tell it "noindex",
 * and a blocked URL can still be listed from links to it, so blocking is the
 * wrong tool for keeping pages out of a search index.
 *
 * What this file does instead is keep crawlers off what is no use to them:
 * /api/ (endpoints, some of them audio), /admin/ and /auth/ (sign-in links).
 *
 * What it deliberately does NOT block:
 *   * /join/ — link-preview crawlers (X, Slack, LinkedIn) obey robots.txt, so
 *     blocking it would stop the invitation preview working. It is noindex by
 *     tag.
 *   * the signed-in routes (/feed and the rest) — a bare ohun.ng link redirects
 *     through /feed to /signup, and a preview crawler that is refused at any step
 *     of that gets no preview at all. They are noindex by tag, and a crawler is
 *     redirected to /signup anyway.
 */
export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: "*",
        allow: "/",
        disallow: ["/api/", "/admin/", "/auth/"],
      },
    ],
    sitemap: `${metadataBase().origin}/sitemap.xml`,
  };
}
