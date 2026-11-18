/**
 * Every sentence on the verification screens that is not in the designs. Plain, and
 * none of it claims more than the check proves (CLAUDE.md hard rule 6).
 */

import { CAMPUS_SHORT } from "@/lib/brand";

export type VerifyMessage = { title: string; body: string };

export const EMAIL_MESSAGES = {
  invalid: {
    title: "Check the address",
    body: "That does not look like an email address.",
  },
  domain: {
    title: `Use your ${CAMPUS_SHORT} student email`,
    body: "It ends in @student.oauife.edu.ng. Other addresses cannot be used here.",
  },
  plus: {
    title: "Leave out the + part",
    body: "Your student email cannot have a + sign in it. Type the address the way your student mailbox shows it.",
  },
} as const satisfies Record<string, VerifyMessage>;

export const REQUEST_MESSAGES = {
  not_set_up: {
    title: "Verification is not available yet",
    body: "It is not switched on for this version of Ohun. Please try again later.",
  },
  limit_member: {
    title: "Too many codes",
    body: "You have asked for the most codes allowed this hour. Try again in an hour.",
  },
  limit_email: {
    title: "Too many codes for that address",
    body: "That address has been sent the most codes allowed this hour. Check its inbox and Spam or Junk, or try again in an hour.",
  },
  cooldown: {
    title: "Wait a minute",
    body: "A new code can be sent 60 seconds after the last one.",
  },
  send_failed: {
    title: "We could not send the email",
    body: "Nothing was sent to you. Wait a minute, then try again.",
  },
  not_member: {
    title: "Sign in again",
    body: "Your session ended. Sign in and try again.",
  },
  unknown: {
    title: "Something went wrong",
    body: "Please try again. If it keeps happening, tell us what you were doing.",
  },
} as const satisfies Record<string, VerifyMessage>;

export const CODE_MESSAGES = {
  bad_shape: {
    title: "Enter the 6 digits",
    body: "The code is 6 numbers, from the email we sent.",
  },
  locked: {
    title: "Too many wrong codes",
    body: "That code is no longer valid. Ask for a new one.",
  },
  expired: {
    title: "That code has expired",
    body: "Codes work for 10 minutes. Ask for a new one.",
  },
  taken: {
    title: "That student email is already used",
    body: "It already verifies another Ohun account. Use a different student email.",
  },
  no_pending: {
    title: "No code is waiting",
    body: "Ask for a code first.",
  },
  unknown: {
    title: "Something went wrong",
    body: "Please try again. If it keeps happening, tell us what you were doing.",
  },
} as const satisfies Record<string, VerifyMessage>;

/** Wrong code: the only message that carries a number. */
export function wrongCodeMessage(attemptsLeft: number): VerifyMessage {
  return {
    title: "That is not the code",
    body:
      attemptsLeft === 1
        ? "Check it and try again. You have 1 attempt left."
        : `Check it and try again. You have ${attemptsLeft} attempts left.`,
  };
}
