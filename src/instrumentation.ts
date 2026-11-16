/**
 * Next's server hook. Error monitoring on the server, and ONLY when
 * NEXT_PUBLIC_SENTRY_DSN is set and this is not `next dev` (SENTRY_DEV=1 turns it
 * on there; next.config.ts): otherwise nothing here imports the SDK, so nothing is
 * loaded and nothing is sent. The imports are dynamic for exactly that
 * reason; a static one would load Sentry for everybody.
 *
 * register() runs once per server start, in each runtime. onRequestError() is
 * called by Next for every error in a route, a server component or a server
 * action, and hands it to Sentry through the same scrubbing as the browser
 * (src/lib/monitoring/options.ts).
 */
export async function register() {
  // Set in next.config.ts: the DSN, except under `next dev` unless SENTRY_DEV=1.
  if (!process.env.NEXT_PUBLIC_SENTRY_ON) return;

  const dsn = process.env.NEXT_PUBLIC_SENTRY_DSN;
  if (!dsn) return;

  const Sentry = await import("@sentry/nextjs");
  const { sentryOptions } = await import("@/lib/monitoring/options");

  Sentry.init(sentryOptions(dsn));
}

export async function onRequestError(
  ...args: Parameters<typeof import("@sentry/nextjs").captureRequestError>
) {
  if (!process.env.NEXT_PUBLIC_SENTRY_ON) return;

  const Sentry = await import("@sentry/nextjs");
  Sentry.captureRequestError(...args);
}
