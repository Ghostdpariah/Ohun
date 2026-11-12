import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  /**
   * content/terms.md and content/privacy.md are read with fs by
   * src/lib/content/pages.ts, and nothing imports them, so Next's dependency
   * tracer has no way to know they exist.
   *
   * This is insurance, not load-bearing today: /terms and /privacy both
   * prerender as static, so the read happens at build time and the parsed text
   * is baked into the HTML — the files are never needed at runtime. The entry
   * matters the moment either page stops being static, which is one cookie
   * read or one searchParams away, and that failure would show up in
   * production only. Leaving it costs nothing.
   *
   * The keys are route paths. Both files are listed under both routes rather
   * than one each, because ContentPage is shared and guessing which route Next
   * attributes the read to is not worth getting wrong.
   */
  outputFileTracingIncludes: {
    "/terms": ["./content/terms.md", "./content/privacy.md"],
    "/privacy": ["./content/terms.md", "./content/privacy.md"],
  },
};

export default nextConfig;
