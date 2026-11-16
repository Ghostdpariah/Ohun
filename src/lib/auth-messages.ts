/**
 * Copy for the signup screen, shared by the server action, the auth callback
 * and the page so the same failure always reads the same way.
 *
 * None of these reveal whether a particular email has an account.
 */
export const SIGNUP_ERRORS = {
  invite_required: {
    title: "You need an invite to get in",
    body: "This account has not redeemed an invite code yet. Enter one below, or ask a friend who is already on Ohun.",
  },
  invite_already_used: {
    title: "That code was just taken",
    body: "Someone redeemed this invite while your link was in flight. Ask the person who sent it for another one.",
  },
  invite_not_found: {
    title: "We could not find that code",
    body: "Check it against the message you were sent, then try again.",
  },
  link_invalid: {
    title: "That sign-in link has expired",
    body: "Links work once and expire quickly. Enter your details and we will send a fresh one.",
  },
  redeem_failed: {
    title: "Something went wrong finishing sign-up",
    body: "You have been signed out. Please try again, and tell us if it keeps happening.",
  },
  rate_limited: {
    title: "Too many attempts",
    body: "Wait a few minutes before trying another code.",
  },
  captcha_required: {
    title: "Complete the security check first",
    body: "Finish the check above the button, then send the link again. If it will not load, reload the page.",
  },
  captcha_failed: {
    title: "The security check did not go through",
    body: "Try the check again, then send the link again.",
  },
  not_configured: {
    title: "Sign-in is not configured",
    body: "Add NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_ANON_KEY to .env.local, then restart the dev server.",
  },
} as const;

export type SignupErrorKey = keyof typeof SIGNUP_ERRORS;

export function isSignupErrorKey(value: string | undefined): value is SignupErrorKey {
  return Boolean(value && value in SIGNUP_ERRORS);
}
