import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";

function isPrefetch(request: NextRequest): boolean {
  const headers = request.headers;

  return (
    headers.get("next-router-prefetch") === "1" ||
    headers.has("next-router-segment-prefetch") ||
    /prefetch/i.test(headers.get("purpose") ?? "") ||
    /prefetch/i.test(headers.get("sec-purpose") ?? "")
  );
}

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
export async function GET(request: NextRequest) {
  // A prefetch is not a visit. This GET ends the session on the server for every
  // device (signOut() is global), so it must never run because something looked
  // ahead: Next's <Link> prefetch sends next-router-prefetch (and the segment
  // variant), and browsers that prefetch or prerender a link send Purpose or
  // Sec-Purpose. Answer those with nothing and leave the session alone. A real
  // tap sends none of them.
  if (isPrefetch(request)) {
    return new NextResponse(null, {
      status: 204,
      headers: { "cache-control": "no-store" },
    });
  }

  const supabase = await createClient();
  await supabase.auth.signOut();

  /*
    The default banner is "you need an invite", which is right for the case
    this route was written for: a session with no profile row.

    It is wrong for the consent interstitial. Somebody signing out from there
    IS a member — they simply declined to agree — and telling them they need
    an invite would be a lie about why they are back at the sign-in screen.

    Compared against one fixed string and never rendered. docs/SECURITY.md:
    never show free text from a URL.
  */
  const quiet = request.nextUrl.searchParams.get("reason") === "terms";

  // signed_out=1 tells /signup that a sign-out has already been attempted, so
  // it renders instead of redirecting again even if the session somehow
  // survives.
  return NextResponse.redirect(
    quiet
      ? `${siteUrl()}/signup?signed_out=1`
      : `${siteUrl()}/signup?error=invite_required&signed_out=1`,
  );
}
