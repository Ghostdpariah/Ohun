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
  return Boolean(process.env.NEXT_PUBLIC_SITE_URL);
}

/**
 * The only source of absolute URLs in the app.
 *
 * Deliberately never derived from the Origin header or the request host: both
 * are client-controlled, and a forged one would turn the magic-link redirect
 * into an open redirect that leaks the token to someone else's domain.
 */
export function siteUrl(): string {
  const url = process.env.NEXT_PUBLIC_SITE_URL;

  if (!url) {
    throw new Error(
      "NEXT_PUBLIC_SITE_URL is not set. It is the only permitted source of " +
        "absolute URLs — see .env.example.",
    );
  }

  return url.replace(/\/$/, "");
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
  return Boolean(pepper && pepper.length >= MIN_PEPPER_LENGTH);
}

export function rateLimitPepper(): string {
  const pepper = process.env.RATE_LIMIT_PEPPER;

  if (!pepper) {
    throw new Error(
      "RATE_LIMIT_PEPPER is not set. Add it to .env.local (server-side only, " +
        "never NEXT_PUBLIC_) — see .env.example.",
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
