/**
 * Environment access in one place.
 *
 * Only two values exist, and both are public by design: the Supabase URL and
 * the anon key, which is shipped to the browser. There is no service_role key
 * anywhere in this app — every privileged operation is a SECURITY DEFINER
 * function in Postgres instead.
 */

const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL;
const SUPABASE_ANON_KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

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

/** Base URL used to build the magic-link redirect. */
export function siteUrl(fallbackOrigin?: string): string {
  return (
    process.env.NEXT_PUBLIC_SITE_URL ??
    fallbackOrigin ??
    "http://localhost:3000"
  ).replace(/\/$/, "");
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
  return Boolean(process.env.RATE_LIMIT_PEPPER);
}

export function rateLimitPepper(): string {
  const pepper = process.env.RATE_LIMIT_PEPPER;

  if (!pepper) {
    throw new Error(
      "RATE_LIMIT_PEPPER is not set. Add it to .env.local (server-side only, " +
        "never NEXT_PUBLIC_) — see .env.example.",
    );
  }

  return pepper;
}
