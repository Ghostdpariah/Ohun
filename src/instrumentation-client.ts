/**
 * Error monitoring in the browser, and ONLY when NEXT_PUBLIC_SENTRY_DSN is set.
 *
 * Next inlines that variable at build time, so with it unset this whole branch,
 * dynamic imports included, is removed from the bundle: no Sentry code is
 * downloaded and no request is made. With it set, the SDK is fetched after the
 * page has started, which means an error in the first moments can be missed, and
 * that is a fair price for not slowing the page down.
 *
 * Everything sent goes through src/lib/monitoring/scrub.ts first.
 */
const dsn = process.env.NEXT_PUBLIC_SENTRY_DSN;

if (dsn) {
  void Promise.all([
    import("@sentry/nextjs"),
    import("@/lib/monitoring/options"),
  ]).then(([Sentry, { sentryOptions }]) => {
    Sentry.init(sentryOptions(dsn));
  });
}
