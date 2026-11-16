/**
 * Error monitoring in the browser, and ONLY when NEXT_PUBLIC_SENTRY_DSN is set and
 * this is not `next dev` (SENTRY_DEV=1 turns it on there; see next.config.ts).
 *
 * Next inlines that variable at build time, so with it unset this whole branch,
 * dynamic imports included, is removed from the bundle: no Sentry code is
 * downloaded and no request is made. With it set, the SDK is fetched only once
 * the page has finished loading and the browser is idle, so it never competes
 * with the screen, the audio or the first taps for a slow phone's connection.
 * The price is that an error in the first seconds can be missed, which is a fair
 * one for a closed beta.
 *
 * Everything sent goes through src/lib/monitoring/scrub.ts first.
 */
const dsn = process.env.NEXT_PUBLIC_SENTRY_DSN;

// NEXT_PUBLIC_SENTRY_ON is set in next.config.ts: the DSN, except under `next dev`
// unless SENTRY_DEV=1. Empty, this whole branch is removed from the bundle.
if (process.env.NEXT_PUBLIC_SENTRY_ON && dsn) {
  const start = () => {
    void Promise.all([
      import("@sentry/nextjs"),
      import("@/lib/monitoring/options"),
    ]).then(([Sentry, { sentryOptions }]) => {
      Sentry.init(sentryOptions(dsn));
    });
  };

  const whenIdle = () => {
    // Safari only gained requestIdleCallback recently, so keep the fallback.
    if (typeof window.requestIdleCallback === "function") {
      window.requestIdleCallback(start, { timeout: 5000 });
    } else {
      window.setTimeout(start, 2000);
    }
  };

  if (document.readyState === "complete") whenIdle();
  else window.addEventListener("load", whenIdle, { once: true });
}
