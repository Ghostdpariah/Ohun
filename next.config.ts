import { execSync } from "node:child_process";
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";

/**
 * The app version: the git commit this build was made from, seven characters.
 * Vercel sets VERCEL_GIT_COMMIT_SHA; on a machine the commit is read from git.
 * Anything that goes wrong is "unknown" and never fails the build. It is public by
 * design (NEXT_PUBLIC_), appears in problem reports, and is the Sentry release.
 */
function appCommit(): string {
  const fromVercel = process.env.VERCEL_GIT_COMMIT_SHA;
  if (fromVercel) return fromVercel.slice(0, 7);

  try {
    return execSync("git rev-parse --short=7 HEAD", {
      stdio: ["ignore", "pipe", "ignore"],
    })
      .toString()
      .trim();
  } catch {
    return "unknown";
  }
}

/**
 * Whether error monitoring runs, decided once here and inlined into the browser
 * and server code as NEXT_PUBLIC_SENTRY_ON ("1" or "", never anything else).
 *
 * On when a DSN is set, EXCEPT under `next dev`, where it stays off unless
 * SENTRY_DEV=1 is set too. Local work throws errors all day (half-written code,
 * a stopped database, a test page on purpose) and every one of them used to land
 * in the same issue list as a real member's, tagged only by an `environment` that
 * is easy to forget to filter. A build (`next build`, and so Vercel and a local
 * `next start`) is a production build and is unaffected: the DSN alone turns it
 * on, as before.
 *
 * Empty means the code behind the flag is removed from the bundle at build time,
 * as it always was for an empty DSN.
 */
function sentryOn(phase: string): "1" | "" {
  if (!process.env.NEXT_PUBLIC_SENTRY_DSN) return "";
  if (phase !== PHASE_DEVELOPMENT_SERVER) return "1";
  return process.env.SENTRY_DEV === "1" ? "1" : "";
}

const nextConfig = (phase: string): NextConfig => ({
  env: {
    NEXT_PUBLIC_APP_COMMIT: appCommit(),
    NEXT_PUBLIC_SENTRY_ON: sentryOn(phase),
  },

  /**
   * The API is JSON and audio, not pages, so there is no <meta> to say noindex
   * with: the header says it. (robots.txt also keeps crawlers off /api/.)
   */
  async headers() {
    return [
      {
        source: "/api/:path*",
        headers: [{ key: "X-Robots-Tag", value: "noindex, nofollow" }],
      },
    ];
  },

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
});

export default nextConfig;
