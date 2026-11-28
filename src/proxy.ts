import { NextResponse, type NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/middleware";
import { selectList } from "@/lib/schema-contract";
import { getTermsVersion } from "@/lib/referrals/terms-cache";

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
 *
 * /unavailable is public because it is what this file rewrites to when the
 * database cannot answer. A failure page that needs a working database to
 * render is not a failure page.
 */
const PUBLIC_PREFIXES = [
  "/signup",
  "/auth",
  "/join",
  "/terms",
  "/privacy",
  "/unavailable",
  // Where somebody lands after deleting their account: they have no session by then.
  "/account-deleted",
  // Metadata a signed-out request has to reach: the link-preview pictures (a
  // crawler has no session) and the web app manifest (a phone installing the app
  // reads it first). robots.txt, sitemap.xml, the icons and favicon are static
  // files the matcher below already leaves alone.
  "/opengraph-image",
  "/twitter-image",
  "/manifest.webmanifest",
];

/** The consent interstitial. Reachable while the terms gate is firing. */
const ACCEPT_TERMS = "/accept-terms";

/** What a suspended member sees, and the only screen they can reach. */
const SUSPENDED = "/suspended";

/**
 * What a member who has not finished onboarding (no name yet, or no intents yet) can
 * reach: the screen itself and the one endpoint that screen calls.
 *
 * /api/song-search is the pinned-song search's fallback, asked when the browser's own
 * request to Apple fails (it does on iPhone Safari). It is called FROM the taste step,
 * where intents are empty by design until Continue (a per-tap write would make the array
 * non-empty and the screen would vanish mid-choice). Without this entry the two gates
 * below answered it with a redirect to /profile, the browser read a page where it
 * expected JSON, and the member saw "Couldn't search just now" with no way to search
 * at all. Consent and suspension are NOT skipped for it, and the route does its own
 * session, is_member() and rate-limit checks.
 *
 * Add a path here only if the onboarding screen itself calls it.
 */
const ONBOARDING_PATHS = ["/profile", "/api/song-search"];

function isOnboardingPath(pathname: string): boolean {
  return ONBOARDING_PATHS.includes(pathname);
}

/**
 * /admin is not advertised. Anybody who has no business there (signed out, no
 * profile, suspended) gets the ordinary 404 for it, from here, instead of a
 * redirect that would say "this address exists, sign in" or "you are suspended".
 * A signed-in member who is simply not a manager gets the same 404 from the admin
 * layout (src/app/admin/layout.tsx), which is the one place that knows roles: the
 * role is never read from the profile here, because is_manager is a column that
 * is deliberately never granted (docs/SECURITY.md).
 */
function isAdminPath(pathname: string): boolean {
  return pathname === "/admin" || pathname.startsWith("/admin/");
}

/** A path that is no page, so rewriting to it renders the app's own 404. */
const NOT_FOUND_PATH = "/admin-not-found";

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
    if (isAdminPath(pathname)) {
      return rewriteTo(request, response, NOT_FOUND_PATH);
    }

    return redirectTo(request, response, "/signup", pathname);
  }

  // ---------------------------------------------------------------------
  // A PREFETCH IS NOT A VISIT. The bottom nav and every in-app link ask Next to
  // prefetch their pages in the background, and each of those requests came
  // through this file and paid for a profile read, so opening one screen cost
  // four more database round trips for screens nobody had opened. A prefetch of
  // one of these dynamic pages returns only the layout and the page's loading
  // skeleton: no member data is rendered for it, so there is nothing for the
  // gates below to protect. Signed-out is still refused above. When the member
  // actually taps, that is a normal request and goes through every gate, which is
  // where a suspension, a lapsed consent or a missing name sends them.
  // ---------------------------------------------------------------------
  //
  // The route guards are not the data boundary (docs/SECURITY.md): every table
  // and function refuses a non-member on its own, so a request that claims to be
  // a prefetch gains a skeleton and nothing else. Two headers, because Next sends
  // one for whole-route prefetches and the other for segment-by-segment ones.
  if (
    request.headers.get("next-router-prefetch") === "1" ||
    request.headers.has("next-router-segment-prefetch")
  ) {
    return response;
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
    if (isAdminPath(pathname)) {
      return rewriteTo(request, response, NOT_FOUND_PATH);
    }

    return redirectTo(request, response, "/signup", pathname, "invite_required");
  }

  // ---------------------------------------------------------------------
  // Suspension gate (0030).
  //
  // A suspended member can reach exactly one screen. It is FIRST, before the
  // consent and onboarding gates, for the same reason consent comes before the
  // name: those gates ask somebody to USE the service, and a suspended member
  // has been told they cannot. Sending them to /accept-terms or /profile would
  // be asking them to do something every call behind it now refuses.
  //
  // This is the screen, not the boundary. is_member() is false for a suspended
  // member (0030), so every policy and function refuses them whatever this file
  // does; the gate is what makes that read as a sentence instead of a broken
  // page. /terms, /privacy and /auth (sign out) are public, so they are reached
  // before this point and stay reachable.
  //
  // The other direction too: somebody whose suspension has been lifted who opens
  // /suspended goes to the feed, not to a page that is no longer true.
  //
  // A redirect, not a rewrite, and no `next`: there is nothing to come back to
  // until an admin lifts it, and when they do the feed is the right place.
  // ---------------------------------------------------------------------
  if (profile.suspended_at) {
    if (pathname === SUSPENDED) return response;

    // /admin says nothing about being suspended: it is just not there.
    if (isAdminPath(pathname)) {
      return rewriteTo(request, response, NOT_FOUND_PATH);
    }

    return redirectTo(request, response, SUSPENDED, pathname, undefined, false);
  }

  if (pathname === SUSPENDED) {
    return redirectTo(request, response, "/feed", pathname, undefined, false);
  }

  // ---------------------------------------------------------------------
  // Consent gate.
  //
  // Fires on BOTH conditions: nobody has ever asked this member (an
  // invite-code member has no consent record at all — redeem_invite never
  // writes one), or they agreed to text that is no longer the text in force
  // because an admin called set_terms_version().
  //
  // Read through the 60-second cache rather than per request. The only way
  // the version changes is set_terms_version(), so a stale read means a
  // member who should be re-prompted is not, for under a minute, and then is.
  // ---------------------------------------------------------------------
  const version = await getTermsVersion(supabase!);

  if (version.status === "error") {
    /*
      THIS FAILS CLOSED, and the fail-open two blocks above is not a
      precedent for it. They are different failures with different costs.

      A failed profiles lookup is ordinary: the row exists, something went
      wrong reading it, and letting the request through costs nothing because
      every page re-reads and every policy still applies in Postgres.

      current_terms_version() raising is not ordinary. 0016 inserts the
      app_settings singleton in the same migration that creates the table and
      the primary key makes a second row impossible, so P0034 means the
      database is not what this code thinks it is. Letting the request through
      would serve the app to somebody whose consent we cannot verify, which is
      the one thing this gate exists to prevent. A broken database is not a
      reason to bypass consent.

      A rewrite rather than a redirect, so the URL is unchanged and a refresh
      retries the real page once the database is healthy again.
    */
    console.error("[proxy:terms]", version.error);
    return rewriteTo(request, response, "/unavailable");
  }

  const needsTerms =
    profile.terms_accepted_at === null ||
    profile.terms_version !== version.version;

  if (needsTerms) {
    if (pathname !== ACCEPT_TERMS) {
      return redirectTo(request, response, ACCEPT_TERMS, pathname);
    }

    // On the interstitial already. Nothing below may run: the name gate would
    // bounce a member who has not chosen a name back to /profile, and /profile
    // would bounce them here again, forever.
    return response;
  }

  // Onboarding gate: until the person has chosen a name, the profile screen is
  // the only thing they can reach. The name generated at sign-up is derived
  // from their email and must never be shown, so nothing else may render it.
  //
  // Deliberately AFTER consent. Picking a display name is using the service,
  // and nobody should be asked to do that before they have agreed to the terms
  // of using it.
  if (!profile.display_name_set && !isOnboardingPath(pathname)) {
    return redirectTo(request, response, "/profile", pathname, undefined, false);
  }

  // ---------------------------------------------------------------------
  // Intents gate.
  //
  // An empty intents array means the person has not said what they are here
  // for, and that is the whole input to matching — a member with none is
  // somebody M4 can do nothing with. 0021 also emptied it for anybody whose
  // only pick was 'open_to_more', which is deliberate: that intent was
  // deleted rather than renamed, so they are being asked again rather than
  // answered for.
  //
  // AFTER the name gate, not before. The taste chips do not render until
  // display_name_set is true — /profile shows the name step instead — so
  // gating on intents first would send somebody to a page that cannot show
  // them the thing they are being sent for. Both gates target /profile, so
  // today the difference is invisible; it stops being invisible the moment
  // the taste picker gets its own route.
  //
  // A redirect, like the gate above it, not a rewrite. The one rewrite in
  // this file is /unavailable, where the URL has to survive so a refresh
  // retries the real page. Here a rewrite would render /profile while the
  // address bar still said /feed, and the chip toggles are server actions
  // whose revalidatePath("/profile") would not touch what /feed rendered —
  // so a tap would appear to do nothing.
  //
  // intents is `not null default '{}'` (0006), so this is an array, never
  // null. /profile is exempt or it redirects to itself forever.
  // ---------------------------------------------------------------------
  if (profile.intents.length === 0 && !isOnboardingPath(pathname)) {
    return redirectTo(request, response, "/profile", pathname, undefined, false);
  }

  return response;
}

/**
 * Serve another route's response at this URL.
 *
 * Middleware cannot render React, so the only way to show a real error page
 * from here is to hand the request to one. Keeps the refreshed auth cookies,
 * exactly as redirectTo does.
 */
function rewriteTo(
  request: NextRequest,
  response: NextResponse,
  pathname: string,
) {
  const url = request.nextUrl.clone();
  url.pathname = pathname;
  url.search = "";

  // A Server Action that is rewritten would be answered with a whole page, which the
  // client cannot read as an action's result ("An unexpected response was received
  // from the server."). It is told to go to that page instead, the same answer
  // redirectTo gives. The two places that rewrite are the database being unreachable
  // (/unavailable) and an admin path with no business being asked for (the 404).
  if (request.headers.has("next-action")) {
    return actionRedirectTo(response, `${url.pathname}${url.search}`);
  }

  const rewrite = NextResponse.rewrite(url);

  response.cookies.getAll().forEach((cookie) => rewrite.cookies.set(cookie));

  return rewrite;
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

  // A Server Action is a fetch() the Next client makes and then reads the answer
  // of. An HTTP redirect is the wrong answer to it, in two ways, and the right
  // one is below.
  //
  //   * A 307 keeps the method, and fetch() follows it by itself: the POST is
  //     re-sent to /signup, which answers with a page. The client wants an
  //     action's result (text/x-component) and has been handed HTML, so it throws
  //     "An unexpected response was received from the server." The person sees
  //     the app's error page and whatever they were saving is lost, when the
  //     truth is only "you are signed out". That is what a member whose session
  //     had ended saw on /accept-terms.
  //   * Next's own answer to redirect() inside an action is not an HTTP redirect.
  //     It is a 200 carrying `x-action-redirect: <url>;<push|replace>`, and the
  //     client navigates. With no Flight data in the body (an empty text/plain
  //     one, which is what Next sends for a redirect off the site) the client does
  //     a full page navigation, which is what is wanted here: the sign-in page,
  //     fresh. Verified against the client in node_modules/next/dist/client/
  //     components/router-reducer/reducers/server-action-reducer.js (Next 16.4):
  //     it accepts a non-RSC response only when this header is present.
  //
  // `replace`, so Back does not return to a form that can no longer be submitted.
  // The URL is built from searchParams above, so it holds no raw ";" (the header
  // is split on it).
  if (request.headers.has("next-action")) {
    return actionRedirectTo(response, `${url.pathname}${url.search}`);
  }

  // A form posted without JavaScript is a Server Action too (no next-action
  // header, the action id rides in the body). The redirect for it has to be a 303,
  // which makes the browser GET the target; a 307 would POST the form at it.
  // Everything else keeps the status it always had.
  const status = request.method === "GET" || request.method === "HEAD" ? 307 : 303;
  const redirect = NextResponse.redirect(url, status);

  // Keep any refreshed auth cookies on the redirect.
  response.cookies.getAll().forEach((cookie) => redirect.cookies.set(cookie));

  return redirect;
}

/**
 * The answer a Server Action's fetch() understands when the person has to go somewhere
 * else: HTTP 200 with `x-action-redirect: <location>;replace`, not an HTTP redirect.
 * See redirectTo for why. Keeps the refreshed auth cookies, like every answer here.
 */
function actionRedirectTo(response: NextResponse, location: string): NextResponse {
  const answer = new NextResponse(null, {
    status: 200,
    headers: {
      "content-type": "text/plain",
      "cache-control": "no-store",
      "x-action-redirect": `${location};replace`,
    },
  });

  response.cookies.getAll().forEach((cookie) => answer.cookies.set(cookie));

  return answer;
}

export const config = {
  matcher: [
    // Everything except Next internals and static files.
    "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico|txt|xml|woff|woff2)$).*)",
  ],
};
