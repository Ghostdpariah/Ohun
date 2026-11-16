import { NextResponse, type NextRequest } from "next/server";
import { createServerClient } from "@supabase/ssr";
import { isSupabaseConfigured, supabaseEnv } from "@/lib/env";
import { supabaseTimingOptions } from "@/lib/supabase/timing";

export type SessionResult = {
  response: NextResponse;
  configured: boolean;
  user: { id: string; email?: string } | null;
  supabase: ReturnType<typeof createServerClient> | null;
};

/**
 * Refreshes the Supabase session cookie and reports who is signed in.
 *
 * The cookie dance is the documented @supabase/ssr pattern: any refreshed
 * token has to be written to BOTH the request (so the current render sees it)
 * and the response (so the browser keeps it).
 */
export async function updateSession(
  request: NextRequest,
): Promise<SessionResult> {
  let response = NextResponse.next({ request });

  if (!isSupabaseConfigured()) {
    return { response, configured: false, user: null, supabase: null };
  }

  const { url, anonKey } = supabaseEnv();

  const supabase = createServerClient(url, anonKey, {
    ...supabaseTimingOptions(),
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet) {
        cookiesToSet.forEach(({ name, value }) =>
          request.cookies.set(name, value),
        );
        response = NextResponse.next({ request });
        cookiesToSet.forEach(({ name, value, options }) =>
          response.cookies.set(name, value, options),
        );
      },
    },
  });

  // getClaims() (not getSession()) verifies the session token's signature, on
  // this machine, against the project's signing keys: no round trip to Supabase
  // Auth on every request, where getUser() made one each time. It refreshes the
  // session first if the token is about to expire, which is the only time this
  // costs a network call, and it falls back to asking the server (as getUser()
  // did) if the project still signs with a shared secret. src/lib/supabase/user.ts
  // says what it does and does not catch.
  const { data } = await supabase.auth.getClaims();
  const claims = data?.claims;

  const user =
    claims && typeof claims.sub === "string"
      ? {
          id: claims.sub,
          email: typeof claims.email === "string" ? claims.email : undefined,
        }
      : null;

  return {
    response,
    configured: true,
    user,
    supabase,
  };
}
