import { NextResponse } from "next/server";
import type { EmailOtpType } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";
import { finishSignIn, safeNext } from "@/lib/auth/finish-sign-in";

/**
 * THE sign-in landing point. Every link the app asks Supabase to send lands here:
 * both server actions that request a link pass `${origin}/auth/confirm` as
 * emailRedirectTo.
 *
 * The Supabase "Magic Link" and "Confirm signup" email templates build the link
 * from that address, not from the project's Site URL, so one Supabase project can
 * serve localhost, a preview and the real domain at once:
 *
 *   {{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=email
 *
 * Two things can arrive, and this handles both:
 *
 *   token_hash + type   the token-hash flow. verifyOtp() consumes the hash once,
 *                       server-side, so the token never reaches client JavaScript
 *                       and the link works in whichever browser opens it. This is
 *                       what the templates in docs/email-templates.md send.
 *   code                the PKCE flow, which is what Supabase's STOCK templates
 *                       send (their link goes through Supabase and comes back here
 *                       with ?code=). exchangeCodeForSession() needs the browser
 *                       that asked for the link, so it only works there. It is
 *                       here so a project whose templates have not been changed
 *                       still signs people in, instead of failing at the very first
 *                       step. It was /auth/callback's whole job, and that route
 *                       stays only for links already sent.
 *
 * Either way everything after is the shared onboarding tail (finishSignIn), and
 * `next` goes through the same safeNext() as it always did.
 */

// Only the two types this app issues. Recovery, invite and email_change tokens
// are deliberately not accepted here.
const ALLOWED_TYPES: EmailOtpType[] = ["email", "magiclink"];

function parseType(value: string | null): EmailOtpType {
  return ALLOWED_TYPES.includes(value as EmailOtpType)
    ? (value as EmailOtpType)
    : "email";
}

export async function GET(request: Request) {
  const { searchParams } = new URL(request.url);
  const tokenHash = searchParams.get("token_hash");
  const code = searchParams.get("code");
  const type = parseType(searchParams.get("type"));
  const next = safeNext(searchParams.get("next"));

  // Absolute URLs come from NEXT_PUBLIC_SITE_URL, never from the request host
  // or the Origin header — both are client-controlled.
  const origin = siteUrl();

  // Neither a token hash nor a code: nothing to verify, and nothing is looked up.
  if (!tokenHash && !code) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const supabase = await createClient();

  // A token hash wins if both somehow arrive: it is the flow this route is for.
  const { error: verifyError } = tokenHash
    ? await supabase.auth.verifyOtp({ token_hash: tokenHash, type })
    : await supabase.auth.exchangeCodeForSession(code as string);

  if (verifyError) {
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
