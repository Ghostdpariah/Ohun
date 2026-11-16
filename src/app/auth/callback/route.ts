import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";
import { finishSignIn, safeNext } from "@/lib/auth/finish-sign-in";

/**
 * KEPT FOR LINKS ALREADY SENT. Nothing asks for this address any more: the two
 * server actions that request a link send emailRedirectTo as /auth/confirm, which
 * handles the PKCE code as well as the token hash (src/app/auth/confirm/route.ts).
 *
 * A magic link is good for an hour, so a link requested just before a deploy
 * still points here, and this route exchanges its code exactly as it always did.
 * It can be deleted once nothing issued before the switch can still be live; the
 * Redirect URLs entry for it can go at the same time.
 */

export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const code = searchParams.get("code");
  const next = safeNext(searchParams.get("next"));

  // Absolute URLs come from NEXT_PUBLIC_SITE_URL, never from the request host
  // or the Origin header — both are client-controlled.
  const origin = siteUrl();

  if (!code) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const supabase = await createClient();

  const { error: exchangeError } =
    await supabase.auth.exchangeCodeForSession(code);

  if (exchangeError) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const result = await finishSignIn(supabase, user, next);

  if (!result.ok) {
    // A referral failure carries its own destination — the join page the
    // person came from, so the consent boxes can re-render. Everything else
    // lands on /signup. The path is built by finish-sign-in from a slug it
    // validated against the column's shape; nothing from the URL reaches here.
    return NextResponse.redirect(
      `${origin}${result.path ?? "/signup"}?error=${result.errorKey}`,
    );
  }

  return NextResponse.redirect(`${origin}${result.path}`);
}
