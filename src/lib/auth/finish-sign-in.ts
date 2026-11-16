import "server-only";

import type { SupabaseClient, User } from "@supabase/supabase-js";
import { logDevError } from "@/lib/log";
import { referralErrorKey } from "@/lib/referrals/messages";
import { SLUG_PATTERN } from "@/lib/referrals/constants";

/**
 * Shared tail of both sign-in routes: /auth/confirm, which takes a token hash or
 * a PKCE code and is where every link now lands, and /auth/callback, kept only
 * for links sent before that switch.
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
  /**
   * `path` overrides the default /signup destination. Used for a referral
   * failure, which belongs back on the join page rather than on the
   * invite-code screen.
   */
  | { ok: false; errorKey: string; path?: string };

/**
 * Only internal paths; blocks open redirects via ?next=.
 *
 * A value is rejected unless it survives every one of these: non-empty, starts
 * with a single "/", no backslash, no control characters, and — after parsing
 * against a fixed base — still resolves to that base's origin. The last check
 * catches anything the string tests miss, because a URL that changes origin
 * cannot be an internal path.
 *
 * Returns pathname + search, so the value is normalised rather than echoed.
 */
const CANONICAL_ORIGIN = "http://localhost";
const CONTROL_CHARACTERS = /[\u0000-\u001F\u007F]/;
const DEFAULT_NEXT = "/feed";

export function safeNext(value: string | null | undefined): string {
  if (!value) return DEFAULT_NEXT;
  if (!value.startsWith("/")) return DEFAULT_NEXT;
  if (value.startsWith("//")) return DEFAULT_NEXT;
  if (value.includes("\\")) return DEFAULT_NEXT;
  if (CONTROL_CHARACTERS.test(value)) return DEFAULT_NEXT;

  let parsed: URL;
  try {
    parsed = new URL(value, CANONICAL_ORIGIN);
  } catch {
    return DEFAULT_NEXT;
  }

  if (parsed.origin !== CANONICAL_ORIGIN) return DEFAULT_NEXT;

  return `${parsed.pathname}${parsed.search}`;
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

  // ---- the referral path, tried first -------------------------------------
  //
  // Both of these come out of auth user_metadata, which anyone holding the
  // public anon key can write. Nothing here trusts them: the slug is handed
  // to redeem_referral(), which validates it against referral_links, and the
  // version is checked against app_settings. The worst a forged slug achieves
  // is crediting the wrong link, and that link's own cap still applies.
  //
  // Checked before the invite code because a referral is the current way in
  // and a code is the admin fallback. Someone who sets both in metadata gets
  // the referral.
  const referralSlug =
    typeof user.user_metadata?.referral_slug === "string"
      ? user.user_metadata.referral_slug
      : "";

  if (referralSlug) {
    return finishReferral(supabase, referralSlug, user, next);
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

    // Dev only, and only the error shape — never the invite code.
    logDevError("redeem_invite", redeemError);

    // Never leave a half-onboarded session sitting around.
    await supabase.auth.signOut();

    return {
      ok: false,
      errorKey: ERROR_BY_FUNCTION_MESSAGE[redeemError.message] ?? "redeem_failed",
    };
  }

  return { ok: true, path: next };
}

/**
 * Redeems a referral link for a caller who has just proved they own the
 * address. Separate function only so the invite-code path above stays exactly
 * as it was.
 */
async function finishReferral(
  supabase: SupabaseClient,
  slug: string,
  user: User,
  next: string,
): Promise<FinishSignInResult> {
  // Each flag is read separately and passed to its own parameter. The join
  // action requires both boxes, so both should be true — but if one is not,
  // the refusal has to come from redeem_referral() looking at the real value.
  // Sending one flag twice would mean a session that ticked only the age box
  // still satisfied the terms check, which is this file inventing consent.
  const ageConfirmed = user.user_metadata?.age_confirmed === true;
  const termsAccepted = user.user_metadata?.terms_accepted === true;
  const termsVersion =
    typeof user.user_metadata?.terms_version === "string"
      ? user.user_metadata.terms_version
      : "";

  const { error } = await supabase.rpc("redeem_referral", {
    p_slug: slug,
    p_age_confirmed: ageConfirmed,
    p_terms_accepted: termsAccepted,
    p_terms_version: termsVersion,
  });

  if (!error) {
    return { ok: true, path: next };
  }

  // Lost a race with another tab or a second click on the same link: the
  // profile exists, so this is a success.
  if (error.message === "already_member") {
    return { ok: true, path: next };
  }

  // Dev only, and only the error shape — never the slug or the address.
  logDevError("redeem_referral", error);

  // ---- why this signs out -------------------------------------------------
  //
  // Every failure here leaves a session with no profile, and this file's rule
  // is that such a session never survives: "Never leave a half-onboarded
  // session sitting around." The invite-code branch above does the same thing
  // for the same reason, and a signed-in non-member is a state the proxy has
  // to special-case everywhere it appears.
  //
  // The alternative was to keep the session and route to /accept-terms on a
  // version mismatch. It is honest too, and it would save the person one
  // email — but it does not work: accept_terms() refuses a caller with no
  // profile (not_a_member, P0031), by design, because joining is
  // redeem_referral()'s job and a second way in with no cap check is exactly
  // what that refusal exists to prevent. Making it work would mean a second
  // submit path on /join that redeems directly instead of emailing, for a case
  // that needs an admin to publish new terms inside one person's email round
  // trip. The extra email is the cheaper honest answer.
  //
  // So: sign out, and send them back to the join page they came from. A
  // version mismatch re-renders the consent boxes against the version now
  // published, which is the P0030 reload path — not a dead end.
  await supabase.auth.signOut();

  const errorKey = referralErrorKey(error);

  return {
    ok: false,
    errorKey,
    // Only ever a path this file built from a validated slug. The slug came
    // from metadata, so it is checked against the column's own shape first —
    // an unvalidated value here would be an open redirect.
    path: SLUG_PATTERN.test(slug) ? `/join/${slug}` : undefined,
  };
}
