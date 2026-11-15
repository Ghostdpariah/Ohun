import {
  referralMessage,
  type ReferralMessage,
} from "@/lib/referrals/messages";

/**
 * Every refusal the report and suspension functions can raise (0030), in words.
 *
 * Keyed by the exception NAME the function raises, which PostgREST hands back as
 * `error.message`, exactly as REFERRAL_ERRORS is: the name survives a code being
 * renumbered. manager_only, admin_only and anything this map does not know fall
 * through to the shared map, so the same refusal reads the same on every screen.
 *
 * No "server-only": the cards render these.
 *
 * The copy tells a manager what happened to the ITEM, never to a person, and
 * never anything about who reported it.
 */
export const REPORT_ERRORS = {
  no_open_report: {
    title: "Nothing open to act on",
    body: "Somebody has already dealt with this one. Reload to see what is left.",
  },
  report_about_you: {
    title: "This one is about you",
    body: "Someone else has to decide it.",
  },
  track_not_takedownable: {
    title: "That track is not live",
    body: "It has already been removed or taken down, so there is nothing to take down.",
  },
  photo_not_takedownable: {
    title: "That photo cannot be taken down",
    body: "It is hidden, already taken down, or no longer there.",
  },
  takedown_not_found: {
    title: "That takedown is no longer in force",
    body: "It has already been reversed. Reload to see the current list.",
  },
  already_suspended: {
    title: "Already suspended",
    body: "They were suspended a moment ago. Reload to see where it stands.",
  },
  not_suspended: {
    title: "Not suspended",
    body: "Their suspension has already been lifted. Reload to see where it stands.",
  },
  demote_first: {
    title: "Demote them first",
    body: "A manager or an admin can only be suspended once an admin has removed the role.",
  },
  cannot_suspend_self: {
    title: "Not yourself",
    body: "You cannot suspend your own account.",
  },
  last_admin: {
    title: "That is the last admin",
    body: "The last active admin cannot be suspended.",
  },
  not_a_member: {
    title: "Sign in again",
    body: "Your session has ended. Sign in, then try again.",
  },
} as const satisfies Record<string, ReferralMessage>;

export type ReportErrorKey = keyof typeof REPORT_ERRORS;

function isReportErrorKey(value: unknown): value is ReportErrorKey {
  return typeof value === "string" && value in REPORT_ERRORS;
}

export function reportMessage(error: {
  code?: string | null;
  message?: string | null;
}): ReferralMessage {
  if (isReportErrorKey(error.message)) return REPORT_ERRORS[error.message];

  return referralMessage(error);
}
