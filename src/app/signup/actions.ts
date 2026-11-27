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

export type SignupMode = "join" | "signin";

export type SignupState =
  | { status: "idle" }
  | { status: "sent"; email: string; mode: SignupMode }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: "code" | "email";
      mode: SignupMode;
    };

/** Must match generate_invite_code(): OHUN-XXXX-XXXX-XXXX, 12 unambiguous chars. */
const CODE_PATTERN = /^OHUN(-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}){3}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Production: 200/hour per IP and 10/hour per email. Development: 100 for both, so
// manual testing does not lock you out of your own signup form for an hour.
//
// The IP ceiling is high on purpose. Students share IP addresses: a whole hostel
// or lecture hall sits behind one campus Wi-Fi address, and Nigerian mobile
// networks put many phones behind one carrier-grade NAT address (CGNAT). At 10/hour
// the first ten people to ask for a code in an hour would lock everybody else on
// that address out. The per-email limit (10/hour) is what stops one inbox being
// flooded; the IP limit only has to stop one machine hammering the form.
const IS_DEVELOPMENT = process.env.NODE_ENV !== "production";
const IP_LIMIT = IS_DEVELOPMENT ? 100 : 200;
const EMAIL_LIMIT = IS_DEVELOPMENT ? 100 : 10;
const WINDOW_SECONDS = 60 * 60;

/**
 * One message for "no such code" and "already used". The pre-check must not
 * tell an attacker which of the two they hit.
 */
const INVITE_UNAVAILABLE =
  "That invite code is not valid, or it has already been used.";

export async function requestSignInLink(
  _previous: SignupState,
  formData: FormData,
): Promise<SignupState> {
  const mode: SignupMode =
    formData.get("mode") === "signin" ? "signin" : "join";

  const code = String(formData.get("code") ?? "")
    .trim()
    .toUpperCase();
  const email = String(formData.get("email") ?? "")
    .trim()
    .toLowerCase();

  if (mode === "join" && !CODE_PATTERN.test(code)) {
    return {
      status: "error",
      mode,
      field: "code",
      message: "Codes look like OHUN-4F7K-2M9Q-X3T7.",
    };
  }

  if (!EMAIL_PATTERN.test(email) || email.length > 254) {
    return {
      status: "error",
      mode,
      field: "email",
      message: "Enter a valid email address.",
    };
  }

  // The security check (Cloudflare Turnstile). Refused here, BEFORE anything is
  // counted or looked up, so a request with no token costs the database nothing.
  // In production this fails closed: no token, no link. Whether the token is
  // genuine is Supabase's to decide when it is passed on below.
  const captchaToken = readCaptchaToken(formData);

  if (captchaRequired() && captchaToken === null) {
    return {
      status: "error",
      mode,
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
      mode,
      title: SIGNUP_ERRORS.not_configured.title,
      message: SIGNUP_ERRORS.not_configured.body,
    };
  }

  const supabase = await createClient();
  const requestHeaders = await headers();

  // Count the attempt before any lookup, so wrong guesses are what costs.
  // check_rate_limit() only ever receives an HMAC digest, never the raw value.
  const [ipAttempt, emailAttempt] = await Promise.all([
    supabase.rpc("check_rate_limit", {
      p_bucket: "ip",
      p_key_hash: pseudonymise(clientIp(requestHeaders)),
      p_limit: IP_LIMIT,
      p_window_seconds: WINDOW_SECONDS,
    }),
    supabase.rpc("check_rate_limit", {
      p_bucket: "email",
      p_key_hash: pseudonymise(email),
      p_limit: EMAIL_LIMIT,
      p_window_seconds: WINDOW_SECONDS,
    }),
  ]);

  if (ipAttempt.error || emailAttempt.error) {
    return {
      status: "error",
      mode,
      message: "We could not check that just now. Try again in a moment.",
    };
  }

  if (ipAttempt.data === false || emailAttempt.data === false) {
    return {
      status: "error",
      mode,
      title: SIGNUP_ERRORS.rate_limited.title,
      message: SIGNUP_ERRORS.rate_limited.body,
    };
  }

  // Joining is the only path that consumes a code, and it is not consumed here.
  if (mode === "join") {
    const { data: redeemable, error: checkError } = await supabase.rpc(
      "invite_is_redeemable",
      { p_code: code },
    );

    if (checkError) {
      return {
        status: "error",
        mode,
        message: "We could not check that code just now. Try again in a moment.",
      };
    }

    if (!redeemable) {
      return { status: "error", mode, field: "code", message: INVITE_UNAVAILABLE };
    }
  }

  // The code rides along in auth metadata so the confirm/callback route can
  // redeem it once the email is verified. It is untrusted input there.
  //
  // The redirect target comes from NEXT_PUBLIC_SITE_URL and nowhere else. The
  // Origin header is never consulted: it is client-controlled, and honouring
  // it would let someone redirect the magic link — and its token — elsewhere.
  const origin = siteUrl();
  const { error: sendError } = await supabase.auth.signInWithOtp({
    email,
    options: {
      // Joining creates the auth user; signing in must never do so.
      shouldCreateUser: mode === "join",
      emailRedirectTo: `${origin}/auth/confirm`,
      ...(mode === "join" ? { data: { invite_code: code } } : {}),
      // Supabase verifies it with Cloudflare, once, and refuses the request if it
      // is false. Left out entirely when there is none (development only).
      ...(captchaToken ? { captchaToken } : {}),
    },
  });

  if (sendError) {
    // Dev only, and only the error shape — never the email or the code.
    logDevError("signInWithOtp", sendError);

    // Supabase's own email throttle, distinct from ours: the person asked for
    // another link too soon.
    if (sendError.code === "over_email_send_rate_limit") {
      return {
        status: "error",
        mode,
        message: "Please wait a minute before asking for another link.",
      };
    }

    // The security check was refused, or there was none and Supabase wants one.
    // Answered before the unknown-account rule below, which must never swallow it.
    if (sendError.code === "captcha_failed" || /captcha/i.test(sendError.message)) {
      return {
        status: "error",
        mode,
        title: SIGNUP_ERRORS.captcha_failed.title,
        message: SIGNUP_ERRORS.captcha_failed.body,
      };
    }

    // Existing members only: never reveal whether the address has an account.
    // Supabase refuses with "Signups not allowed for otp" when the user does
    // not exist, and we answer exactly as we would for a real send.
    const unknownAccount =
      /signups? not allowed/i.test(sendError.message) ||
      sendError.code === "otp_disabled" ||
      sendError.code === "user_not_found";

    if (mode === "signin" && unknownAccount) {
      return { status: "sent", email, mode };
    }

    return {
      status: "error",
      mode,
      message: "We could not send the link. Try again in a minute.",
    };
  }

  return { status: "sent", email, mode };
}
