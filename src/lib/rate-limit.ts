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

/**
 * The caller's IP, as far as it can be trusted.
 *
 * Lives here rather than in one action because /signup and /join/[slug] both
 * bucket by it, and two copies of this is how the two drift — one of them
 * learning about a new header and the other not.
 *
 * x-vercel-forwarded-for is set at the edge and cannot be spoofed by the
 * client. x-forwarded-for CAN be, so it is deliberately not consulted: reading
 * it would let anyone mint a fresh rate-limit bucket per request by sending a
 * different value, which is worse than no limit because it looks like one.
 *
 * Local development and unrecognised proxies share the single bucket "unknown"
 * rather than getting no limit at all.
 */
export function clientIp(requestHeaders: Headers): string {
  const vercel = requestHeaders.get("x-vercel-forwarded-for");
  if (vercel) {
    const first = vercel.split(",")[0]?.trim();
    if (first) return first;
  }

  const real = requestHeaders.get("x-real-ip");
  if (real) return real.trim();

  return "unknown";
}
