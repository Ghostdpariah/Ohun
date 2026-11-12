"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { acceptTerms, getCurrentTermsVersion } from "@/lib/referrals/queries";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";
import { JOIN_FIELDS } from "@/lib/referrals/constants";
import { safeNext } from "@/lib/auth/finish-sign-in";

/**
 * The consent interstitial's one write.
 *
 * It calls accept_terms(), which is idempotent and never creates a profile:
 * joining is redeem_referral()'s or redeem_invite()'s job, and both record
 * consent themselves. This is only for a member who already exists and has
 * either never been asked (an invite-code member) or agreed to text that is no
 * longer in force.
 *
 * Note what the SQL does and does not take. accept_terms(p_terms_version,
 * p_age_confirmed) has no parameter for the terms box: agreeing to the terms
 * IS calling it with the version in force. So both boxes are required here and
 * only the age flag travels, which is why the terms box is checked in this
 * action rather than left to the database.
 */

const ACCEPT_TERMS_PATH = "/accept-terms";

export type AcceptState =
  | { status: "idle" }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: "consent";
      /**
       * Set when the version moved under the person. The page re-reads and
       * re-renders the boxes against the text now published; it never records
       * consent against wording nobody showed them.
       */
      staleVersion?: boolean;
    };

export async function recordConsent(
  _previous: AcceptState,
  formData: FormData,
): Promise<AcceptState> {
  const submittedVersion = String(
    formData.get(JOIN_FIELDS.termsVersion) ?? "",
  ).trim();

  // Absent from the payload when unticked, so presence is the value.
  const ageConfirmed = formData.get(JOIN_FIELDS.ageConfirmed) !== null;
  const termsAccepted = formData.get(JOIN_FIELDS.termsAccepted) !== null;

  if (!ageConfirmed || !termsAccepted) {
    return {
      status: "error",
      field: "consent",
      title: REFERRAL_ERRORS.consent_required.title,
      message: REFERRAL_ERRORS.consent_required.body,
    };
  }

  // Read the version fresh rather than trusting the hidden field. The field is
  // client-writable like every other, and accept_terms() refuses anything that
  // is not the version in force anyway (P0030) — catching it here means the
  // common case of an admin publishing while this page sat open produces a
  // re-render with the new text instead of a refusal.
  const current = await getCurrentTermsVersion();

  if (current.status === "error") {
    const copy = referralMessage(current.error);
    return { status: "error", title: copy.title, message: copy.body };
  }

  if (submittedVersion !== current.data) {
    return {
      status: "error",
      staleVersion: true,
      title: REFERRAL_ERRORS.terms_version_mismatch.title,
      message: REFERRAL_ERRORS.terms_version_mismatch.body,
    };
  }

  const result = await acceptTerms({
    termsVersion: current.data,
    ageConfirmed,
  });

  if (result.status === "error") {
    const copy = referralMessage(result.error);

    // P0030 can still arrive: an admin can publish in the moment between the
    // read above and this call. Same handling, so the person sees the new text
    // rather than a dead end.
    return {
      status: "error",
      staleVersion: result.error.message?.trim() === "terms_version_mismatch",
      title: copy.title,
      message: copy.body,
    };
  }

  /*
    The proxy reads terms_accepted_at and terms_version from the profiles row
    on every request, so the gate stops firing as soon as this commits. There
    is nothing to invalidate in terms-cache.ts either: that caches the version
    in force, which this call did not change.

    revalidatePath clears the cached render of the interstitial itself, so a
    back-navigation does not show a stale consent form.
  */
  revalidatePath("/accept-terms");

  /*
    safeNext already rejects an off-site or malformed destination and falls
    back to /feed. The one thing it cannot know is that coming back HERE is a
    loop: the gate no longer fires, so the interstitial would bounce straight
    out again. Cheaper to refuse the value than to rely on that bounce.

    redirect() works by throwing, so it is the last statement and sits in no
    try block where a catch could swallow it.
  */
  const next = safeNext(String(formData.get("next") ?? ""));

  redirect(next === ACCEPT_TERMS_PATH ? "/feed" : next);
}
