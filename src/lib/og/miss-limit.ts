/**
 * A per-address ceiling on link-preview MISSES, kept in this server's memory.
 *
 * The join page caps misses per address (the join_miss bucket, an hour at a time)
 * so that walking through candidate slugs costs somebody something; see the long
 * note on src/app/join/[slug]/page.tsx. The preview image answers the same
 * question (is this slug an open link, and what is it called?) and so would be a
 * way round that cap. It cannot use the database limiter, because that counts by
 * WRITING, and the image route writes nothing. So it counts here instead.
 *
 * Weaker, and meant to be: each server instance counts alone, and the count is
 * lost on a restart. It is enough for what it is for. Once an address has had its
 * allowance of misses, every further request from it gets the DEFAULT picture
 * whether or not the slug is open, so a hit looks like a miss and there is
 * nothing left to learn by guessing. A real link preview is a hit, and a few
 * misses (somebody sharing a mistyped link) do not come near the ceiling.
 *
 * Pure but for the clock, which is passed in.
 */
const LIMIT = 20;
const WINDOW_MS = 60 * 60 * 1000;
const SWEEP_AT = 5000;

type Window = { start: number; count: number };

const windows = new Map<string, Window>();

function windowStart(now: number): number {
  return Math.floor(now / WINDOW_MS) * WINDOW_MS;
}

/** True once this address has used its allowance of misses this hour. */
export function overMissLimit(ip: string, now: number = Date.now()): boolean {
  const current = windows.get(ip);
  return (
    current !== undefined &&
    current.start === windowStart(now) &&
    current.count >= LIMIT
  );
}

/** Count one miss against this address. */
export function recordMiss(ip: string, now: number = Date.now()): void {
  const start = windowStart(now);

  if (windows.size >= SWEEP_AT) {
    for (const [key, value] of windows) {
      if (value.start < start) windows.delete(key);
    }
  }

  const current = windows.get(ip);

  if (!current || current.start < start) {
    windows.set(ip, { start, count: 1 });
  } else {
    current.count += 1;
  }
}

/** For tests only. */
export function resetMissLimit(): void {
  windows.clear();
}
