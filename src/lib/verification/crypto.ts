import "server-only";

import { createHmac, randomInt } from "node:crypto";
import { oauEmailPepper, rateLimitPepper } from "@/lib/env";
import { CODE_LENGTH } from "@/lib/verification/constants";
import { pseudonymise } from "@/lib/rate-limit";

/**
 * Every hash and every secret value in the verification flow, and the reasons each one
 * uses the secret it does.
 *
 *   student email  HMAC-SHA-256 with OAU_EMAIL_PEPPER, and that secret is used for
 *                  NOTHING ELSE. It must never be rotated or lost: the hash is what makes
 *                  one student email verify one account (docs/SECURITY.md).
 *   the code       HMAC-SHA-256 with RATE_LIMIT_PEPPER, over a fixed prefix, the member's
 *                  id and the code. A code lives ten minutes, so a rotation of that secret
 *                  costs nobody anything, which is why it is not the email's.
 *   member limit   pseudonymise() with its own prefix, the same helper every other bucket
 *                  uses.
 *
 * Nothing here logs, and the plain email and the plain code never leave the caller.
 */

/** Six digits, from the system's own random source, never Math.random(). */
export function newCode(): string {
  return String(randomInt(0, 10 ** CODE_LENGTH)).padStart(CODE_LENGTH, "0");
}

/** Null when OAU_EMAIL_PEPPER is not set: the caller says verification is not available. */
export function hashStudentEmail(normalisedEmail: string): string | null {
  const pepper = oauEmailPepper();

  if (!pepper) return null;

  return createHmac("sha256", pepper)
    .update(normalisedEmail, "utf8")
    .digest("hex");
}

export function hashCode(userId: string, code: string): string {
  return createHmac("sha256", rateLimitPepper())
    .update(`oau-code:${userId}:${code}`, "utf8")
    .digest("hex");
}

/** The key of the per-member bucket (a digest, never the id). */
export function memberLimitKey(userId: string): string {
  return pseudonymise(`oau-member:${userId}`);
}
