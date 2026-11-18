import { OAU_EMAIL_DOMAIN } from "@/lib/verification/constants";

/**
 * The rules for a student email, in one pure place the form and the action share.
 *
 * Lowercased and trimmed, because that is what is hashed: the same address typed in
 * another case or with spaces must be the same address, or one student could verify
 * twice. The database cannot enforce any of this (it only ever sees a hash), so this is
 * the lock, not a convenience.
 *
 * Three refusals, each with its own plain message (src/lib/verification/messages.ts):
 *   invalid  not an address
 *   domain   not exactly @student.oauife.edu.ng
 *   plus     a "+" in the part before the @. Microsoft 365 delivers "name+anything@" to
 *            "name@", so allowing it would let one student verify as many accounts as
 *            they like.
 */

export type StudentEmailResult =
  | { ok: true; email: string }
  | { ok: false; reason: "invalid" | "domain" | "plus" };

/** Letters, digits and . _ - : what a student mailbox name is made of. */
const LOCAL_PART = /^[a-z0-9._-]+$/;

export function normaliseStudentEmail(input: string): StudentEmailResult {
  const email = input.trim().toLowerCase();

  if (email === "" || email.length > 254 || /\s/.test(email)) {
    return { ok: false, reason: "invalid" };
  }

  const parts = email.split("@");

  if (parts.length !== 2 || parts[0] === "" || parts[1] === "") {
    return { ok: false, reason: "invalid" };
  }

  const [local, domain] = parts;

  if (`@${domain}` !== OAU_EMAIL_DOMAIN) {
    return { ok: false, reason: "domain" };
  }

  if (local.includes("+")) {
    return { ok: false, reason: "plus" };
  }

  if (!LOCAL_PART.test(local)) {
    return { ok: false, reason: "invalid" };
  }

  return { ok: true, email };
}

/**
 * The only form of the address that is ever kept or shown: its first character, three
 * dots, the domain. Built here, passed to the database with the hashes, and the one
 * trace of the address left after the email is sent (0037, request_oau_code).
 */
export function maskStudentEmail(email: string): string {
  return `${email.slice(0, 1)}•••${OAU_EMAIL_DOMAIN}`;
}
