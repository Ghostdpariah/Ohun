/**
 * A 60-second, in-process cache for current_terms_version() (0019).
 *
 * src/proxy.ts needs the version in force on every authenticated request, to
 * decide whether the member has consented to the text that is actually
 * published. One RPC per request would double the proxy's database work for a
 * value that changes a few times a year.
 *
 * NO INVALIDATION, on purpose. The only way the application changes the version
 * is set_terms_version() (0018), which an admin calls from /admin/links. So the
 * worst case is a stale read for up to 60 seconds after that call: a member who
 * should be re-prompted is not, for less than a minute, and then is. It is
 * self-healing within the TTL and there is nothing to wire up — a cache that
 * needs invalidating is a cache that can be left un-invalidated.
 *
 * (A direct UPDATE in the SQL editor bypasses set_terms_version() and is just
 * as stale for the same minute. That is not a case worth building for.)
 *
 * FAILURES ARE NOT CACHED. Only a successful read is stored, so a transient
 * fault does not pin an error for a minute; the next request retries. This
 * matters because the proxy treats a failure here as fatal — see the comment
 * on the terms gate.
 *
 * ---------------------------------------------------------------------------
 * This file is imported by src/proxy.ts, which runs in the middleware chain.
 * It therefore must NOT import "server-only", next/headers, or
 * @/lib/supabase/server — any of those would either throw or drag the cookie
 * store into a place that has its own request object. The caller passes the
 * client it already has. That is rule 5 in CLAUDE.md, and it is the bug that
 * cost a day once already.
 * ---------------------------------------------------------------------------
 */

const TTL_MS = 60_000;

type Cached = {
  version: string;
  expiresAt: number;
};

let cached: Cached | null = null;

export type TermsVersionResult =
  | { status: "ok"; version: string }
  | { status: "error"; error: { code: string; message: string } };

/**
 * The minimal shape this needs from a Supabase client. Typing it structurally
 * rather than importing SupabaseClient keeps the middleware bundle from
 * pulling in the full client types for one call.
 */
type RpcClient = {
  rpc: (
    fn: string,
    args?: Record<string, unknown>,
  ) => PromiseLike<{
    data: unknown;
    error: { code?: string | null; message?: string | null } | null;
  }>;
};

export async function getTermsVersion(
  client: RpcClient,
): Promise<TermsVersionResult> {
  if (cached && cached.expiresAt > Date.now()) {
    return { status: "ok", version: cached.version };
  }

  const { data, error } = await client.rpc("current_terms_version");

  if (error) {
    return {
      status: "error",
      error: {
        code: error.code ?? "unknown",
        message: error.message ?? "no message",
      },
    };
  }

  // 0019 raises settings_missing (P0034) rather than returning null, so a null
  // here means something other than a missing singleton — a renamed function,
  // a stale schema cache. Either way it is not a version, and must not be
  // treated as one: comparing a member's stored version against null never
  // matches, which would hold every member on the interstitial.
  if (typeof data !== "string" || data.length === 0) {
    return {
      status: "error",
      error: {
        code: "unexpected",
        message: "current_terms_version returned no version",
      },
    };
  }

  cached = { version: data, expiresAt: Date.now() + TTL_MS };

  return { status: "ok", version: data };
}

/** Tests only. */
export function clearTermsVersionCache(): void {
  cached = null;
}
