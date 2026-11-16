import { execSync } from "node:child_process";
import type { NextConfig } from "next";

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

const nextConfig: NextConfig = {
  env: { NEXT_PUBLIC_APP_COMMIT: appCommit() },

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
