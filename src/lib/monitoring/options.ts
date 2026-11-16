import type { Breadcrumb, ErrorEvent } from "@sentry/nextjs";
import { scrubBreadcrumb, scrubEvent } from "@/lib/monitoring/scrub";

/**
 * The one set of Sentry options, for the browser and the server. A type import is
 * all that touches the SDK here; it is erased, so reading this file loads nothing.
 *
 * Deliberately NOT here, and therefore off:
 *   * session replay (no replayIntegration, and no replay sample rates);
 *   * performance tracing (no tracesSampleRate, which means none);
 *   * default PII (sendDefaultPii is false, so no IP address and no cookies);
 *   * logs and local variables, which are off by default and stay off.
 *
 * What is sent still goes through scrubEvent() and scrubBreadcrumb(), which cut
 * emails, handles, phone numbers and query strings (src/lib/monitoring/scrub.ts).
 */
export function sentryOptions(dsn: string) {
  return {
    dsn,
    sendDefaultPii: false,
    maxBreadcrumbs: 20,
    environment: process.env.NODE_ENV,
    // The git commit baked in at build (next.config.ts): which version broke.
    release: process.env.NEXT_PUBLIC_APP_COMMIT,
    // Browser noise that is never a bug in this app.
    ignoreErrors: [
      "ResizeObserver loop limit exceeded",
      "ResizeObserver loop completed with undelivered notifications.",
    ],
    denyUrls: [/^chrome-extension:\/\//i, /^moz-extension:\/\//i, /^safari-extension:\/\//i],
    beforeSend: (event: ErrorEvent) => scrubEvent(event),
    beforeBreadcrumb: (crumb: Breadcrumb) => scrubBreadcrumb(crumb),
  };
}
