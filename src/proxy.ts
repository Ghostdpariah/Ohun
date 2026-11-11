import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/middleware";
import { selectList } from "@/lib/schema-contract";

/**
 * Routes that must stay reachable without a session.
 *
 * /join is here because an invite link is opened by someone who is not a
 * member yet — that is the entire point of it. The page decides what to show
 * from referral_link_status(), which anon may call; it does not rely on being
 * guarded.
 *
 * /terms and /privacy are public because the join page and the consent
 * interstitial both link to them, and a person has to be able to read what
 * they are agreeing to before they have an account.
 */
const PUBLIC_PREFIXES = ["/signup", "/auth", "/join", "/terms", "/privacy"];

function isPublic(pathname: string): boolean {
  return PUBLIC_PREFIXES.some(
    (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
  );
}

/**
 * Route guards. Next 16 renamed the `middleware` file convention to `proxy`:
 * same behaviour, clearer name (it is a network boundary in front of the app).
 */
export async function proxy(request: NextRequest) {
  const { response, configured, user, supabase } = await updateSession(request);

  // Without Supabase credentials the app still has to render (design review,
  // local UI work), so routing guards are skipped rather than 500-ing.
  if (!configured) return response;

  const { pathname } = request.nextUrl;

  if (isPublic(pathname)) return response;

  if (!user) {
    return redirectTo(request, response, "/signup", pathname);
  }

  // Signed in but no profile row means the invite was never redeemed.
  // One primary-key lookup; the cookie-based shortcut is noted in the README.
  const { data: profile, error: profileError } = await supabase!
    .from("profiles")
    .select(selectList("profiles"))
    .eq("id", user.id)
    .maybeSingle();

  if (profileError) {
    // A failed lookup is not an absent profile. Treating it as one would sign
    // people out over a schema fault, so let the request through and let the
    // page render the error with its code and message.
    console.error("[proxy:profiles]", {
      code: profileError.code ?? null,
      message: profileError.message ?? null,
    });
    return response;
  }

  if (!profile) {
    return redirectTo(request, response, "/signup", pathname, "invite_required");
  }

  // Onboarding gate: until the person has chosen a name, the profile screen is
  // the only thing they can reach. The name generated at sign-up is derived
  // from their email and must never be shown, so nothing else may render it.
  if (!profile.display_name_set && pathname !== "/profile") {
    return redirectTo(request, response, "/profile", pathname, undefined, false);
  }

  return response;
}

function redirectTo(
  request: NextRequest,
  response: NextResponse,
  pathname: string,
  from: string,
  error?: string,
  keepNext = true,
) {
  const url = request.nextUrl.clone();
  url.pathname = pathname;
  url.search = "";

  if (error) {
    url.searchParams.set("error", error);
  } else if (keepNext && from !== "/" && from !== pathname) {
    url.searchParams.set("next", `${from}${request.nextUrl.search}`);
  }

  const redirect = NextResponse.redirect(url);

  // Keep any refreshed auth cookies on the redirect.
  response.cookies.getAll().forEach((cookie) => redirect.cookies.set(cookie));

  return redirect;
}

export const config = {
  matcher: [
    // Everything except Next internals and static files.
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico|txt|xml|woff|woff2)$).*)",
  ],
};
