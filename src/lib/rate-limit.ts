import "server-only";

import { createHmac } from "node:crypto";
import { rateLimitPepper } from "@/lib/env";

/**
 * HMAC-SHA256 of a normalised identifier, keyed with a server-only pepper.
 *
 * This is pseudonymisation, not encryption: the digest is stable, so attempts
 * from the same IP or email still land in the same bucket, but it cannot be
 * reversed by hashing candidate values without also holding the pepper. The
 * plain IP and email never leave this process.
 *
 * Lowercasing and trimming happen before hashing so that "A@x.com " and
 * "a@x.com" share a bucket. Harmless for IPv4/IPv6.
 */
export function pseudonymise(value: string): string {
  return createHmac("sha256", rateLimitPepper())
    .update(value.trim().toLowerCase(), "utf8")
    .digest("hex");
}
