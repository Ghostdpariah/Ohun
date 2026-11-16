"use server";

import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import {
  isRateLimitConfigured,
  isSiteUrlConfigured,
  isSupabaseConfigured,
  siteUrl,
} from "@/lib/env";
import { clientIp, pseudonymise } from "@/lib/rate-limit";
import { logDevError } from "@/lib/log";
import { SIGNUP_ERRORS } from "@/lib/auth-messages";
import { captchaRequired, readCaptchaToken } from "@/lib/captcha/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";
import { getLinkStatus } from "@/lib/referrals/queries";
import {
  EMAIL_MAX_LENGTH,
  EMAIL_PATTERN,
  JOIN_FIELDS,
  JOIN_LIMITS,
  JOIN_WINDOW_SECONDS,
  SLUG_PATTERN,
  normaliseSlug,
} from "@/lib/referrals/constants";

/**
 * The join page's server action: validate, rate-limit, then send a magic link.
 *
 * It does NOT create the profile. That happens in /auth/callback once the
 * person has proved they own the address, which is the only point at which
 * consent can be attributed to anybody.
 */

export type JoinState =
  | { status: "idle" }
  | { status: "sent"; email: string }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: "email" | "consent";
      /**
       * Set when the refusal was a version mismatch. The page re-renders the
       * form against the version the status call just returned, so the person
       * can consent again to the text that is now published.
       */
      staleVersion?: boolean;
    };

const DEV = process.env.NODE_ENV !== "production";

/**
 * Production uses the ceilings in constants.ts. Development raises them so
 * manual testing cannot lock you out of your own join page for an hour.
 */
function limitFor(which: keyof typeof JOIN_LIMITS): number {
  return DEV ? 1000 : JOIN_LIMITS[which].limit;
}

export async function requestJoinLink(
  _previous: JoinState,
  formData: FormData,
): Promise<JoinState> {
  const slug = normaliseSlug(String(formData.get(JOIN_FIELDS.slug) ?? ""));
  const email = String(formData.get(JOIN_FIELDS.email) ?? "")
    .trim()
    .toLowerCase();
  const submittedVersion = String(
    formData.get(JOIN_FIELDS.termsVersion) ?? "",
  ).trim();

  // Checkboxes are absent from the payload when unticked, so presence is the
  // value. Nothing here trusts them — redeem_referral() requires both again.
  const ageConfirmed = formData.get(JOIN_FIELDS.ageConfirmed) !== null;
  const termsAccepted = formData.get(JOIN_FIELDS.termsAccepted) !== null;

  // The slug arrives in a hidden field, which is client-controlled like every
  // other field. A malformed one cannot match a row, but validating here keeps
  // a junk value out of the rate-limit buckets and the status cache.
  if (!SLUG_PATTERN.test(slug)) {
    return {
      status: "error",
      title: REFERRAL_ERRORS.referral_invalid.title,
      message: REFERRAL_ERRORS.referral_invalid.body,
    };
  }

  if (!EMAIL_PATTERN.test(email) || email.length > EMAIL_MAX_LENGTH) {
    return {
      status: "error",
      field: "email",
      message: "Enter a valid email address.",
    };
  }

  if (!ageConfirmed || !termsAccepted) {
    return {
      status: "error",
      field: "consent",
      title: REFERRAL_ERRORS.consent_required.title,
      message: REFERRAL_ERRORS.consent_required.body,
    };
  }

  // The security check (Cloudflare Turnstile), refused before anything is counted
  // or looked up. Production fails closed: no token, no link. Supabase decides
  // whether the token is genuine when it is passed on below.
  const captchaToken = readCaptchaToken(formData);

  if (captchaRequired() && captchaToken === null) {
    return {
      status: "error",
      title: SIGNUP_ERRORS.captcha_required.title,
      message: SIGNUP_ERRORS.captcha_required.body,
    };
  }

  if (
    !isSupabaseConfigured() ||
    !isRateLimitConfigured() ||
    !isSiteUrlConfigured()
  ) {
    return {
      status: "error",
      title: SIGNUP_ERRORS.not_configured.title,
      message: SIGNUP_ERRORS.not_configured.body,
    };
  }

  const supabase = await createClient();
  const requestHeaders = await headers();

  // Counted before any lookup, so a wrong guess is what costs. check_rate_limit
  // only ever receives an HMAC digest — never the raw IP or address.
  const [ipAttempt, emailAttempt] = await Promise.all([
    supabase.rpc("check_rate_limit", {
      p_bucket: JOIN_LIMITS.ip.bucket,
      p_key_hash: pseudonymise(clientIp(requestHeaders)),
      p_limit: limitFor("ip"),
      p_window_seconds: JOIN_WINDOW_SECONDS,
    }),
    supabase.rpc("check_rate_limit", {
      p_bucket: JOIN_LIMITS.email.bucket,
      p_key_hash: pseudonymise(email),
      p_limit: limitFor("email"),
      p_window_seconds: JOIN_WINDOW_SECONDS,
    }),
  ]);

  if (ipAttempt.error || emailAttempt.error) {
    return {
      status: "error",
      message: "We could not check that just now. Try again in a moment.",
    };
  }

  if (ipAttempt.data === false || emailAttempt.data === false) {
    return {
      status: "error",
      title: SIGNUP_ERRORS.rate_limited.title,
      message: SIGNUP_ERRORS.rate_limited.body,
    };
  }

  // Re-read the link, bypassing the 30-second cache. A stale "open" is fine for
  // rendering a page and not fine for sending an email on: the link may have
  // filled, been switched off, or the campus may have closed since the render.
  const status = await getLinkStatus(slug, { forceFresh: true });

  if (status.status === "error") {
    const copy = referralMessage(status.error);
    return { status: "error", title: copy.title, message: copy.body };
  }

  if (status.data.status !== "open") {
    // One message for full / closed / invalid, from the shared map. Which
    // ceiling is binding is deliberately not disclosed.
    const key =
      status.data.status === "full"
        ? "referral_full"
        : status.data.status === "closed"
          ? "signups_closed"
          : "referral_invalid";

    return {
      status: "error",
      title: REFERRAL_ERRORS[key].title,
      message: REFERRAL_ERRORS[key].body,
    };
  }

  // Catch a version bump here rather than after the email round trip. The
  // same mismatch is re-checked by redeem_referral() in the callback — an
  // admin can bump while the email is in flight — but catching it now means
  // the common case costs the person nothing.
  if (submittedVersion !== status.data.terms_version) {
    return {
      status: "error",
      staleVersion: true,
      title: REFERRAL_ERRORS.terms_version_mismatch.title,
      message: REFERRAL_ERRORS.terms_version_mismatch.body,
    };
  }

  // The redirect target comes from NEXT_PUBLIC_SITE_URL and nowhere else. The
  // Origin header is never consulted: it is client-controlled, and honouring
  // it would let someone redirect the magic link — and its token — elsewhere.
  const origin = siteUrl();

  const { error: sendError } = await supabase.auth.signInWithOtp({
    email,
    options: {
      shouldCreateUser: true,
      emailRedirectTo: `${origin}/auth/callback`,
      // Verified by Supabase with Cloudflare, once. Left out only in development
      // with no site key.
      ...(captchaToken ? { captchaToken } : {}),
      // These three ride along in auth user_metadata, which anyone holding the
      // public anon key can write — so they are a convenience for the callback,
      // never a source of truth. redeem_referral() re-validates every one that
      // matters: the terms version against app_settings, both consent flags,
      // the link's own cap, the campus caps, and whether the link's owner is
      // the caller (a self-referral is stored as null rather than counted).
      data: {
        referral_slug: slug,
        // Written as the values that actually arrived, not as literal `true`.
        // Both are true by the time execution reaches here, so the difference
        // is invisible today — but a flag recorded as a constant is a flag the
        // callback cannot check, and redeem_referral() refusing on its own
        // evidence is the whole point of sending them.
        age_confirmed: ageConfirmed,
        terms_accepted: termsAccepted,
        terms_version: status.data.terms_version,
      },
    },
  });

  if (sendError) {
    // Dev only, and only the error shape — never the email or the slug.
    logDevError("join:signInWithOtp", sendError);

    if (sendError.code === "over_email_send_rate_limit") {
      return {
        status: "error",
        message: "Please wait a minute before asking for another link.",
      };
    }

    // The security check was refused, or there was none and Supabase wants one.
    if (sendError.code === "captcha_failed" || /captcha/i.test(sendError.message)) {
      return {
        status: "error",
        title: SIGNUP_ERRORS.captcha_failed.title,
        message: SIGNUP_ERRORS.captcha_failed.body,
      };
    }

    return {
      status: "error",
      message: "We could not send the link. Try again in a minute.",
    };
  }

  return { status: "sent", email };
}
