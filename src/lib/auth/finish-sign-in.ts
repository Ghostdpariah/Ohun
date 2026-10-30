import "server-only";

import type { SupabaseClient, User } from "@supabase/supabase-js";

/**
 * Shared tail of both sign-in routes: /auth/confirm (token-hash, production)
 * and /auth/callback (PKCE code, development and the default email template).
 *
 * By the time this runs the person has proved they own the email address. What
 * is left is onboarding: redeem the invite stashed in auth metadata, or let an
 * existing member straight through.
 */

const ERROR_BY_FUNCTION_MESSAGE: Record<string, string> = {
  invite_already_used: "invite_already_used",
  invite_not_found: "invite_not_found",
  not_authenticated: "link_invalid",
};

export type FinishSignInResult =
  | { ok: true; path: string }
  | { ok: false; errorKey: string };

/** Only internal paths; blocks open redirects via ?next=. */
export function safeNext(value: string | null | undefined): string {
  if (!value || !value.startsWith("/") || value.startsWith("//")) {
    return "/feed";
  }
  return value;
}

export async function finishSignIn(
  supabase: SupabaseClient,
  user: User,
  next: string,
): Promise<FinishSignInResult> {
  const { data: existingProfile } = await supabase
    .from("profiles")
    .select("id")
    .eq("id", user.id)
    .maybeSingle();

  if (existingProfile) {
    return { ok: true, path: next };
  }

  const inviteCode =
    typeof user.user_metadata?.invite_code === "string"
      ? user.user_metadata.invite_code
      : "";

  if (!inviteCode) {
    await supabase.auth.signOut();
    return { ok: false, errorKey: "invite_required" };
  }

  const { error: redeemError } = await supabase.rpc("redeem_invite", {
    p_code: inviteCode,
  });

  if (redeemError) {
    // Lost a race with another tab or a second click: the profile exists, so
    // this is a success, not a failure.
    if (redeemError.message === "already_member") {
      return { ok: true, path: next };
    }

    // Never leave a half-onboarded session sitting around.
    await supabase.auth.signOut();

    return {
      ok: false,
      errorKey: ERROR_BY_FUNCTION_MESSAGE[redeemError.message] ?? "redeem_failed",
    };
  }

  return { ok: true, path: next };
}
