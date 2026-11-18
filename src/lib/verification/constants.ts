/**
 * Shared by the verification screens, their server actions and the badge. No
 * "server-only" and no "use server": client components import it, and a "use server"
 * file may export only async functions (docs/SECURITY.md lessons 5 and 9).
 *
 * What the database decides (migration 0037): a code lives 10 minutes, five wrong
 * attempts kill it, 60 seconds between codes. What the APP decides, because the
 * database never sees an address: the domain, the plus-sign rule and the two rate limits
 * below. The wording is fixed by docs/DECISIONS.md, "OAU verification", and CLAUDE.md
 * hard rule 6: the badge may say only what the check proves.
 */

import { CAMPUS_FULL, CAMPUS_SHORT } from "@/lib/brand";

/** The only addresses that can verify, compared after lowercasing and trimming. */
export const OAU_EMAIL_DOMAIN = "@student.oauife.edu.ng";

/**
 * The verification wording. The short campus name stays in the badge, the headline and the
 * buttons (everyday copy); the full name is in the explanation. All of it reads from the
 * brand module (src/lib/brand.ts). None of it claims more than the check proves
 * (CLAUDE.md hard rule 6): a code was read at a student address, and that is all.
 */
export const VERIFY_HEADLINE = `Verify your ${CAMPUS_SHORT} student email`;
export const STUDENT_EMAIL_LABEL = `Your ${CAMPUS_SHORT} student email`;
export const VERIFY_DONE_HEADLINE = `Your ${CAMPUS_SHORT} student email is verified`;
export const VERIFY_EXPLANATION = `We send a 6-digit code to your ${CAMPUS_FULL} student email, the one that ends in ${OAU_EMAIL_DOMAIN}. It shows that you can read mail at that address. It does not confirm who you are, that you are enrolled, or how old you are.`;

export const CODE_LENGTH = 6;
export const CODE_LIFETIME_MINUTES = 10;

/** Per member: 5 codes an hour. Keyed on an HMAC of the member's id. */
export const MEMBER_CODE_LIMIT = {
  bucket: "oau_code",
  limit: 5,
  windowSeconds: 3600,
} as const;

/** Per student email: 3 codes an hour. Keyed on the student email hash. */
export const EMAIL_CODE_LIMIT = {
  bucket: "oau_email",
  limit: 3,
  windowSeconds: 3600,
} as const;

export const VERIFY_PATH = "/profile/verify";

export const VERIFY_FIELDS = {
  email: "email",
  code: "code",
} as const;

export const BADGE_LABEL = `${CAMPUS_SHORT} verified`;

/** What tapping the badge says. Exactly this: it is the whole claim. */
export const BADGE_EXPLANATION =
  "Verified with an @student.oauife.edu.ng email. It doesn't confirm identity or age.";

/** The nudge banner is dismissible for a week, remembered in this browser only. */
export const NUDGE_DISMISS_DAYS = 7;
export const NUDGE_STORAGE_KEY = "ohun.verify-nudge-until";

/** What verify_oau_code() returns (0037). */
export const VERIFY_STATUSES = [
  "verified",
  "wrong",
  "locked",
  "expired",
  "taken",
  "no_pending",
  "already_verified",
] as const;

export type VerifyStatus = (typeof VERIFY_STATUSES)[number];

export function isVerifyStatus(value: unknown): value is VerifyStatus {
  return (
    typeof value === "string" &&
    (VERIFY_STATUSES as readonly string[]).includes(value)
  );
}
