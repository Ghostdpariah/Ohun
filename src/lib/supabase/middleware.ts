import { NextResponse, type NextRequest } from "next/server";
import { createServerClient } from "@supabase/ssr";
import { isSupabaseConfigured, supabaseEnv } from "@/lib/env";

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

  // getUser() (not getSession()) validates the token with Supabase Auth.
  const {
    data: { user },
  } = await supabase.auth.getUser();

  return {
    response,
    configured: true,
    user: user ? { id: user.id, email: user.email } : null,
    supabase,
  };
}
