/**
 * A 30-second, in-process cache for referral_link_status().
 *
 * Why it exists: /join/[slug] renders for anyone holding a URL, signed in or
 * not, and the status function counts rows — the link's joins, the campus
 * headcount, and the day's joins. Without a cache, a shared link doing the
 * rounds in a WhatsApp group turns every open into three counts, and a script
 * walking slugs turns each miss into the same.
 *
 * What it is NOT. This is a module-level Map, so:
 *
 *   * it is per server instance. On Vercel that means per lambda, and a cold
 *     start begins empty. It reduces load; it does not guarantee that any
 *     given slug is counted at most twice a minute across the fleet.
 *   * it is lost on redeploy, which is fine — the worst case is one extra
 *     count per slug.
 *   * it is NOT a rate limit, and is not a substitute for one. The per-IP
 *     miss ceiling in the join action is the thing that stops enumeration;
 *     this only stops the same slug being recounted. They are separate
 *     because a cache helps an attacker as much as anyone else.
 *
 * Misses are cached too, deliberately: 'invalid' is the cheapest answer to
 * produce and the one an enumeration attempt asks for most.
 *
 * The size cap is load-bearing. Without it, a request for a million distinct
 * random slugs would put a million entries in a Map that nothing ever clears —
 * a memory exhaustion bug reachable by anyone with the URL. Insertion order is
 * eviction order, which is not strictly least-recently-used, but a Map keeps
 * insertion order for free and LRU would need a second structure to hold data
 * nobody asked to keep.
 */

import type { ReferralLinkStatus } from "@/lib/referrals/constants";

const TTL_MS = 30_000;

/**
 * 500 slugs is far more than the campus will ever have links (a few hundred at
 * most), so in normal use nothing is ever evicted. The cap only bites under
 * enumeration, which is exactly when it should.
 */
const MAX_ENTRIES = 500;

type Entry = {
  value: ReferralLinkStatus;
  expiresAt: number;
};

const cache = new Map<string, Entry>();

/** Returns the cached status for a slug, or null when there is nothing fresh. */
export function readStatusCache(slug: string): ReferralLinkStatus | null {
  const entry = cache.get(slug);

  if (!entry) return null;

  if (entry.expiresAt <= Date.now()) {
    cache.delete(slug);
    return null;
  }

  return entry.value;
}

export function writeStatusCache(slug: string, value: ReferralLinkStatus): void {
  // Delete before setting so a refreshed slug moves to the end of the
  // insertion order and is not the next thing evicted.
  cache.delete(slug);

  if (cache.size >= MAX_ENTRIES) {
    // Map iteration is insertion-ordered, so the first key is the oldest.
    const oldest = cache.keys().next();
    if (!oldest.done) cache.delete(oldest.value);
  }

  cache.set(slug, { value, expiresAt: Date.now() + TTL_MS });
}

/** Tests only. Nothing in the app invalidates by hand; entries age out. */
export function clearStatusCache(): void {
  cache.clear();
}
