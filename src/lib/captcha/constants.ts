/**
 * Cloudflare Turnstile, as the app uses it. Pure values and functions with no
 * server imports, so the widget (a client component) and the two server actions
 * that request a sign-in link can share them.
 *
 * ---- who verifies the token ---------------------------------------------------
 *
 * SUPABASE does, not the app. The widget produces a one-use token in the
 * browser, the server action passes it to supabase.auth.signInWithOtp() as
 * `captchaToken`, and Supabase checks it with Cloudflare using the SECRET key
 * kept in the Supabase dashboard (Authentication, Bot and Abuse Protection).
 * The app never holds the secret, and there is no Turnstile secret in its
 * environment. Only the public SITE key lives here.
 *
 * That has one consequence worth saying out loud: the app can make sure a token
 * is SENT, and it does, but it is Supabase's "Enable CAPTCHA protection" switch
 * that makes a missing or false one FAIL. With that switch off, everything here
 * still works and protects nothing. docs/captcha.md has the steps for both.
 *
 * ---- when a token is required ---------------------------------------------------
 *
 * Production always requires one and fails CLOSED: with no site key the widget
 * cannot render, so the form says so and the action refuses to request a link at
 * all, rather than quietly sending one unprotected. Development requires one
 * only when a site key is set, so a developer without a Cloudflare widget can
 * still sign in locally.
 *
 * NODE_ENV is "production" on Vercel PREVIEW deployments too, so a preview needs
 * the site key as well (docs/captcha.md).
 */

/** The form field the widget's token travels in. */
export const CAPTCHA_FIELD = "captcha_token";

/** Turnstile tokens are at most 2048 characters. Anything longer is not one. */
export const CAPTCHA_TOKEN_MAX = 2048;

/**
 * The public site key, or null. `process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY` is
 * written out in full on purpose: Next inlines a NEXT_PUBLIC_ variable into the
 * browser bundle only where it sees the whole name.
 */
export function turnstileSiteKey(): string | null {
  const key = process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY?.trim();
  return key ? key : null;
}

export function captchaRequired(): boolean {
  return process.env.NODE_ENV === "production" || turnstileSiteKey() !== null;
}

/**
 * The token out of a submitted form, or null when there is none or it cannot be
 * one. Shape only: whether it is genuine is Supabase's question, never this
 * function's, and nothing here logs it.
 */
export function readCaptchaToken(formData: FormData): string | null {
  const raw = formData.get(CAPTCHA_FIELD);

  if (typeof raw !== "string") return null;

  const token = raw.trim();

  return token.length > 0 && token.length <= CAPTCHA_TOKEN_MAX ? token : null;
}
