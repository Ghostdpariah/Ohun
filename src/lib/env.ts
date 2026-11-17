/**
 * Environment access in one place.
 *
 * Two of these are public by design: the Supabase URL and the anon key, which
 * ships to the browser. There is no service_role key anywhere in this app —
 * every privileged operation is a SECURITY DEFINER function in Postgres.
 */

const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL;
const SUPABASE_ANON_KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

/** Shortest acceptable pepper. Anything less is not worth calling a secret. */
const MIN_PEPPER_LENGTH = 32;

/** The value shipped in .env.example. Using it unmodified is a configuration bug. */
const PEPPER_PLACEHOLDER = "replace-with-openssl-rand-hex-32";

/** Development only, and only when NEXT_PUBLIC_SITE_URL is unset. */
const DEV_FALLBACK_SITE_URL = "http://localhost:3000";

export function isSupabaseConfigured(): boolean {
  return Boolean(SUPABASE_URL && SUPABASE_ANON_KEY);
}

export function supabaseEnv(): { url: string; anonKey: string } {
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
    throw new Error(
      "Supabase is not configured. Copy .env.example to .env.local and set " +
        "NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY.",
    );
  }

  return { url: SUPABASE_URL, anonKey: SUPABASE_ANON_KEY };
}

export function isSiteUrlConfigured(): boolean {
  return (
    Boolean(process.env.NEXT_PUBLIC_SITE_URL) ||
    process.env.NODE_ENV !== "production"
  );
}

/**
 * The only source of absolute URLs in the app.
 *
 * Production must set NEXT_PUBLIC_SITE_URL and fails loudly without it. In
 * development an unset value falls back to localhost so the flow is testable
 * with no configuration.
 *
 * Deliberately never derived from the Origin header or the request host: both
 * are client-controlled, and a forged one would turn the magic-link redirect
 * into an open redirect that leaks the token to someone else's domain.
 */
export function siteUrl(): string {
  const url = process.env.NEXT_PUBLIC_SITE_URL;

  if (url) {
    return url.replace(/\/$/, "");
  }

  if (process.env.NODE_ENV === "production") {
    throw new Error(
      "NEXT_PUBLIC_SITE_URL must be set in production. It is the only " +
        "permitted source of absolute URLs — see .env.example.",
    );
  }

  return DEV_FALLBACK_SITE_URL;
}

/**
 * Transactional email, server-side.
 *
 * Both are server-only and must never be prefixed NEXT_PUBLIC_: the key would
 * be inlined into the browser bundle and anybody could send mail from our
 * domain.
 *
 * This is NOT the same configuration as the magic links. Those are sent by
 * Supabase through its own SMTP settings, which the app never sees; these go
 * from the app straight to Resend's HTTP API. The same provider and the same
 * sending domain, two separate credentials.
 *
 * Returns null rather than throwing, and that is deliberate. The one caller
 * sends mail AFTER a decision has already been written to the database. A
 * missing key must degrade to "decided, not emailed" — never to an exception
 * that loses the decision the manager just made.
 */
export function emailEnv(): { apiKey: string; from: string } | null {
  const apiKey = process.env.RESEND_API_KEY;
  const from = process.env.EMAIL_FROM;

  if (!apiKey || !from) return null;

  return { apiKey, from };
}

export function isEmailConfigured(): boolean {
  return emailEnv() !== null;
}

/**
 * The FALLBACK address for the emails a person at the team should see: a new
 * artist application and a new report, and the reply-to on the owner emails.
 *
 * Since migration 0035 those two arrival emails go to every manager and admin who
 * has not been switched off (src/lib/email/recipients.ts). This address is used for
 * them only when that list is empty or cannot be read, so an arrival is never
 * silently unannounced. The owner emails (takedown, suspension, reversal) are
 * unchanged: they still set it as the reply-to, so an owner who writes back
 * reaches a person.
 *
 * Null when unset, and the caller then sends nothing.
 */
export function applicationsNotifyEmail(): string | null {
  return process.env.APPLICATIONS_NOTIFY_EMAIL || null;
}

/**
 * The key notification_recipients() (0035) answers to. Server-only, never
 * NEXT_PUBLIC_: it is what stops an ordinary member from reading every manager's
 * address with the public anon key. The database stores only its SHA-256 hash.
 *
 * Null when unset, and the arrival emails then use the fallback address. It is
 * never logged and never returned to a browser.
 */
export function notifyRecipientsKey(): string | null {
  return process.env.NOTIFY_RECIPIENTS_KEY || null;
}

/**
 * The secret the OAU student email is hashed with (HMAC-SHA-256) before it reaches the
 * database. Server-only, never NEXT_PUBLIC_. Used for that and NOTHING ELSE: not for the
 * code hash, not for a rate-limit key of anything but the student-email bucket.
 *
 * IT MUST NEVER BE ROTATED OR LOST. The hash of a student email is what makes one
 * student email verify one account (private.oau_verified_emails, 0037). A new value
 * would hash every address differently, so every student who has verified could verify
 * a second account, and a lost value cannot be recovered from the hashes. Keep a copy
 * in a password manager. docs/SECURITY.md and the runbook say the same.
 *
 * Null when unset: verification then refuses to start (the screen says it is not set up)
 * rather than hashing with an empty key.
 */
export function oauEmailPepper(): string | null {
  const value = process.env.OAU_EMAIL_PEPPER;

  return value && value.length >= 32 ? value : null;
}

/**
 * Server-only pepper for rate-limit pseudonymisation.
 *
 * Deliberately NOT prefixed NEXT_PUBLIC_: this value must never be inlined
 * into a browser bundle. It stays on the server and is used as the HMAC key
 * for IP and email digests, so a database dump alone cannot be reversed by
 * hashing candidate addresses.
 */
export function isRateLimitConfigured(): boolean {
  const pepper = process.env.RATE_LIMIT_PEPPER;
  return Boolean(
    pepper &&
      pepper.length >= MIN_PEPPER_LENGTH &&
      pepper !== PEPPER_PLACEHOLDER,
  );
}

export function rateLimitPepper(): string {
  const pepper = process.env.RATE_LIMIT_PEPPER;

  if (!pepper) {
    throw new Error(
      "RATE_LIMIT_PEPPER is not set. Add it to .env.local (server-side only, " +
        "never NEXT_PUBLIC_) — see .env.example.",
    );
  }

  if (pepper === PEPPER_PLACEHOLDER) {
    throw new Error(
      "RATE_LIMIT_PEPPER is still the .env.example placeholder. Generate a " +
        "real one with: openssl rand -hex 32",
    );
  }

  if (pepper.length < MIN_PEPPER_LENGTH) {
    throw new Error(
      `RATE_LIMIT_PEPPER must be at least ${MIN_PEPPER_LENGTH} characters ` +
        `(got ${pepper.length}). Generate one with: openssl rand -hex 32`,
    );
  }

  return pepper;
}
