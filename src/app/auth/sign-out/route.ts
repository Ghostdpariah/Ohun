import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";

/**
 * Clears the session and returns to /signup with the invite_required message.
 *
 * This exists because a Server Component cannot write cookies. Calling
 * signOut() while rendering /signup leaves the session cookie untouched, so a
 * signed-in user with no profile row would keep bouncing: the proxy sends them
 * to /signup, /signup sends them to /feed, the proxy sends them back. A Route
 * Handler *can* write the cleared cookies, so the loop ends here.
 *
 * Reachable without a session: /auth is in the proxy's public prefixes.
 */
export async function GET() {
  const supabase = await createClient();
  await supabase.auth.signOut();

  // signed_out=1 tells /signup that a sign-out has already been attempted, so
  // it renders instead of redirecting again even if the session somehow
  // survives.
  return NextResponse.redirect(
    `${siteUrl()}/signup?error=invite_required&signed_out=1`,
  );
}
