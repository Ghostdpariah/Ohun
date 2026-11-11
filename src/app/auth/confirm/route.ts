import { NextResponse } from "next/server";
import type { EmailOtpType } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";
import { siteUrl } from "@/lib/env";
import { finishSignIn, safeNext } from "@/lib/auth/finish-sign-in";

/**
 * Primary sign-in landing point: token-hash flow.
 *
 * The Supabase "Magic Link" email template is customised to link here:
 *
 *   {{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=email
 *
 * verifyOtp() consumes the hash once, server-side, so the token never reaches
 * client JavaScript. Everything after that is the shared onboarding tail.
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
  const type = parseType(searchParams.get("type"));
  const next = safeNext(searchParams.get("next"));

  // Absolute URLs come from NEXT_PUBLIC_SITE_URL, never from the request host
  // or the Origin header — both are client-controlled.
  const origin = siteUrl();

  if (!tokenHash) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const supabase = await createClient();

  const { error: verifyError } = await supabase.auth.verifyOtp({
    token_hash: tokenHash,
    type,
  });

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
