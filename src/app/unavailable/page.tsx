import type { Metadata } from "next";

export const metadata: Metadata = {
  title: "Temporarily unavailable — Ohun",
};

/**
 * What src/proxy.ts rewrites to when current_terms_version() cannot be read.
 *
 * ---- why this page exists at all ----------------------------------------
 *
 * Middleware cannot render React, so the proxy's only way to show a real page
 * is to hand the request to one. The alternative was letting the request
 * through, which would serve the app to somebody whose consent cannot be
 * verified — and a broken database is not a reason to bypass consent.
 *
 * ---- why it takes nothing ------------------------------------------------
 *
 * No search params, no props, no database. A fixed page.
 *
 * It takes no parameters because it must render when the database is the
 * thing that is broken: anything it had to look up could fail the same way
 * and leave the failure page failing. And it accepts nothing from the URL
 * because the proxy reaches it by REWRITE, so the address bar still shows
 * whatever the person asked for — a page that echoed a parameter here would
 * be showing text from a URL on a route anyone can call directly, which
 * docs/SECURITY.md rules out.
 *
 * The real code and message are in the server log, from the proxy's own
 * console.error. Nothing about the schema is said here.
 */
export default function UnavailablePage() {
  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col justify-center px-5 pb-[env(safe-area-inset-bottom)] pt-[env(safe-area-inset-top)]">
      <h1 className="text-[26px] font-extrabold leading-[1.15] tracking-[-0.6px]">
        Ohun is temporarily unavailable
      </h1>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">
        Something is wrong on our side, not with your account. Nothing you have
        done is lost.
      </p>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">
        Try again in a few minutes. If it is still like this, tell us — it will
        not fix itself.
      </p>
    </main>
  );
}
