import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";

/**
 * Magic-link landing point.
 *
 * 1. Exchange the one-time code for a session (this is what proves the person
 *    owns the email address).
 * 2. If they already have a profile, they are done.
 * 3. Otherwise redeem the invite that was stashed in auth metadata at signup.
 *    redeem_invite() is SECURITY DEFINER and keyed on auth.uid(), so this runs
 *    with the user's own session — no service_role key involved.
 * 4. If redemption fails, sign out so the half-onboarded session cannot sit
 *    around, and send them back with a message they can act on.
 */

const ERROR_BY_FUNCTION_MESSAGE: Record<string, string> = {
  invite_already_used: "invite_already_used",
  invite_not_found: "invite_not_found",
  not_authenticated: "link_invalid",
};

function safeNext(value: string | null): string {
  if (!value || !value.startsWith("/") || value.startsWith("//")) {
    return "/feed";
  }
  return value;
}

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const next = safeNext(searchParams.get("next"));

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

  const { data: existingProfile } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", user.id)
    .maybeSingle();

  if (existingProfile) {
    return NextResponse.redirect(`${origin}${next}`);
  }

  const inviteCode =
    typeof user.user_metadata?.invite_code === "string"
      ? user.user_metadata.invite_code
      : "";

  if (!inviteCode) {
    await supabase.auth.signOut();
    return NextResponse.redirect(`${origin}/signup?error=invite_required`);
  }

  const { error: redeemError } = await supabase.rpc("redeem_invite", {
    p_code: inviteCode,
  });

  if (redeemError) {
    // Lost a race with another tab or a second click: the profile exists, so
    // this is a success, not a failure.
    if (redeemError.message === "already_member") {
      return NextResponse.redirect(`${origin}${next}`);
    }

    await supabase.auth.signOut();

    const key =
      ERROR_BY_FUNCTION_MESSAGE[redeemError.message] ?? "redeem_failed";

    return NextResponse.redirect(`${origin}/signup?error=${key}`);
  }

  return NextResponse.redirect(`${origin}${next}`);
}
