"use client";

import { useEffect } from "react";

/**
 * The last resort: something broke so badly that no screen could draw. It
 * replaces the whole page, which is why it has to supply <html> and <body> and
 * cannot lean on the app's stylesheet. It says one honest thing and offers the
 * one useful action.
 *
 * The error goes to Sentry only when NEXT_PUBLIC_SENTRY_DSN is set and this is not
 * `next dev` without SENTRY_DEV=1 (next.config.ts); otherwise it
 * goes nowhere, as it always did. The report is scrubbed like every other
 * (src/lib/monitoring/scrub.ts).
 */
export default function GlobalError({
  error,
}: {
  error: Error & { digest?: string };
}) {
  useEffect(() => {
    if (!process.env.NEXT_PUBLIC_SENTRY_ON) return;

    void import("@sentry/nextjs").then((Sentry) => {
      Sentry.captureException(error);
    });
  }, [error]);

  return (
    <html lang="en">
      <body
        style={{
          colorScheme: "light dark",
          fontFamily: "system-ui, sans-serif",
          margin: 0,
          padding: "2rem 1.25rem",
          maxWidth: 480,
        }}
      >
        <h1 style={{ fontSize: 22 }}>Something went wrong</h1>
        <p style={{ lineHeight: 1.5 }}>
          We could not show this page. This is a fault on our side, not yours.
          Reloading usually fixes it.
        </p>
        <button
          type="button"
          onClick={() => window.location.reload()}
          style={{ height: 48, padding: "0 1.5rem", fontSize: 16 }}
        >
          Reload
        </button>
      </body>
    </html>
  );
}
