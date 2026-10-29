"use server";

import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { isRateLimitConfigured, isSupabaseConfigured, siteUrl } from "@/lib/env";
import { pseudonymise } from "@/lib/rate-limit";
import { SIGNUP_ERRORS } from "@/lib/auth-messages";

export type SignupState =
  | { status: "idle" }
  | { status: "sent"; email: string }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: "code" | "email";
    };

const CODE_PATTERN = /^OHUN-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Deliberately loose enough for a shared campus network, tight enough that
// guessing a 16-character code is hopeless: 10/hour per IP, 5/hour per email.
const IP_LIMIT = 10;
const EMAIL_LIMIT = 5;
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
  const code = String(formData.get("code") ?? "")
    .trim()
    .toUpperCase();
  const email = String(formData.get("email") ?? "")
    .trim()
    .toLowerCase();

  if (!CODE_PATTERN.test(code)) {
    return {
      status: "error",
      field: "code",
      message: "Codes look like OHUN-4F7K-2M9Q-X3T7.",
    };
  }

  if (!EMAIL_PATTERN.test(email) || email.length > 254) {
    return {
      status: "error",
      field: "email",
      message: "Enter a valid email address.",
    };
  }

  if (!isSupabaseConfigured() || !isRateLimitConfigured()) {
    return {
      status: "error",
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
      message: "We could not check that code just now. Try again in a moment.",
    };
  }

  if (ipAttempt.data === false || emailAttempt.data === false) {
    return {
      status: "error",
      title: SIGNUP_ERRORS.rate_limited.title,
      message: SIGNUP_ERRORS.rate_limited.body,
    };
  }

  // Existence and unused-ness only; the code is not consumed here.
  const { data: redeemable, error: checkError } = await supabase.rpc(
    "invite_is_redeemable",
    { p_code: code },
  );

  if (checkError) {
    return {
      status: "error",
      message: "We could not check that code just now. Try again in a moment.",
    };
  }

  if (!redeemable) {
    return { status: "error", field: "code", message: INVITE_UNAVAILABLE };
  }

  // The code rides along in auth metadata so the callback can redeem it once
  // the email is verified. It is untrusted input there and is re-validated.
  const origin = siteUrl(requestHeaders.get("origin") ?? undefined);
  const { error: sendError } = await supabase.auth.signInWithOtp({
    email,
    options: {
      emailRedirectTo: `${origin}/auth/callback`,
      data: { invite_code: code },
    },
  });

  if (sendError) {
    return {
      status: "error",
      message: "We could not send the link. Try again in a minute.",
    };
  }

  return { status: "sent", email };
}

function clientIp(requestHeaders: Headers): string {
  // Vercel sets x-forwarded-for with the client IP first, then any proxies.
  // Taking the first entry is what keeps the bucket per-client rather than
  // per-proxy. x-real-ip covers other hosts; "unknown" degrades to a shared
  // bucket rather than silently skipping the limit.
  const forwarded = requestHeaders.get("x-forwarded-for");
  if (forwarded) {
    const first = forwarded.split(",")[0]?.trim();
    if (first) return first;
  }

  return requestHeaders.get("x-real-ip") ?? "unknown";
}
