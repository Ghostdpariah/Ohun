import { NextResponse } from "next/server";
import type { EmailOtpType } from "@supabase/supabase-js";
import { createClient } from "@/lib/supabase/server";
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

const ALLOWED_TYPES: EmailOtpType[] = [
  "email",
  "magiclink",
  "signup",
  "recovery",
  "invite",
  "email_change",
];

function parseType(value: string | null): EmailOtpType {
  return ALLOWED_TYPES.includes(value as EmailOtpType)
    ? (value as EmailOtpType)
    : "email";
}

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const tokenHash = searchParams.get("token_hash");
  const type = parseType(searchParams.get("type"));
  const next = safeNext(searchParams.get("next"));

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
    return NextResponse.redirect(`${origin}/signup?error=${result.errorKey}`);
  }

  return NextResponse.redirect(`${origin}${result.path}`);
}
