import { browserFamily, osFamily } from "@/lib/monitoring/browser";

/**
 * Report a failure that the app handled, to Sentry, from the browser.
 *
 * For the failures a person sees as a polite error line and Sentry would
 * otherwise never hear about, because the code caught them. An uncaught error
 * is reported by the SDK on its own; this is for the ones we swallowed on
 * purpose and still need to understand.
 *
 * Off unless NEXT_PUBLIC_SENTRY_DSN is set and this is not `next dev` without
 * SENTRY_DEV=1, exactly like the rest of the monitoring (the flag is worked out in
 * next.config.ts): Next inlines it at build time, so with it unset the
 * block below is removed and nothing is downloaded. With it set the SDK is
 * loaded on the first failure, which is never on the way to a first paint.
 *
 * WHAT MAY BE PASSED. A fixed message, short tag values and a few numbers or
 * booleans. Never what the person typed, an error object (its message can hold
 * a piece of the response, and the browser's own JSON error quotes the body),
 * a URL, or anything from a response. The event still goes through the scrub
 * (options.ts) like every other one, which is the safety net and not a licence.
 *
 * The browser and the platform are added here as tags, because the scrub
 * removes the User-Agent header that would otherwise say.
 *
 * Capped per page view. A person typing into a search box that is failing would
 * otherwise send one event per pause, and a flood teaches nothing the first few
 * do not; the cap also keeps one bad network from using the monthly quota.
 */
const MAX_PER_PAGE_VIEW = 5;
let sent = 0;

export function reportClientFailure(report: {
  /** Fixed text. It is the event's title, so it is also what groups them. */
  message: string;
  /** Short strings. Searchable and filterable in Sentry. */
  tags: Record<string, string>;
  /** Numbers and booleans that help read the failure but are not filtered on. */
  extra?: Record<string, number | boolean | string>;
  /** Which events count as the same problem. */
  fingerprint: string[];
}): void {
  if (process.env.NEXT_PUBLIC_SENTRY_ON) {
    if (sent >= MAX_PER_PAGE_VIEW) return;
    sent += 1;

    const userAgent =
      typeof navigator === "undefined" ? "" : navigator.userAgent;

    const tags = {
      ...report.tags,
      browser: browserFamily(userAgent),
      os: osFamily(userAgent),
    };

    void import("@sentry/nextjs")
      .then((Sentry) => {
        Sentry.captureMessage(report.message, {
          level: "warning",
          tags,
          extra: report.extra,
          fingerprint: report.fingerprint,
        });
      })
      .catch(() => {
        // Reporting is best effort. It must never throw into the screen that
        // is already showing an error.
      });
  }
}
