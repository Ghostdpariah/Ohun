import {
  SONG_SEARCH_LIMIT,
  SONG_SEARCH_WINDOW_SECONDS,
} from "@/lib/profile/constants";

/**
 * The per-member allowance on the song-search fallback, with a stop-gap.
 *
 * The real limit is the database's: check_rate_limit() with the bucket
 * `song_search`, which exists only once migration 0033 is applied. Until then,
 * and any time the database cannot be asked, the call RAISES, and a limiter that
 * turns every raise into "refuse" would make the whole fallback depend on a
 * migration that has not run. So when the database cannot answer, a counter in
 * this server's own memory answers instead, with the same ceiling.
 *
 * That is weaker, and it is meant to be: each server instance counts alone, so a
 * member whose requests land on several instances gets a few times the allowance.
 * It still stops one member, or one script on one connection, from using up the
 * shared Apple allowance, which is its whole job, and it is never "open": it
 * fails TO a limit, not to nothing. A definite answer from the database ("over")
 * is always believed; only an error falls through.
 *
 * Pure: the caller passes in the function that asks the database, so this can be
 * run without one. The key is already an HMAC digest, never a member id.
 */

type Rpc = (args: {
  p_bucket: string;
  p_key_hash: string;
  p_limit: number;
  p_window_seconds: number;
}) => PromiseLike<{ data: unknown; error: unknown }>;

export type Allowance = {
  allowed: boolean;
  /** Which counter decided. "memory" means the database could not answer. */
  via: "database" | "memory";
};

type Window = { start: number; count: number };

const windows = new Map<string, Window>();

/** Past this many tracked members the expired windows are swept. */
const SWEEP_AT = 5000;

function memoryAllowance(key: string, now: number): boolean {
  const length = SONG_SEARCH_WINDOW_SECONDS * 1000;
  const start = Math.floor(now / length) * length;

  if (windows.size >= SWEEP_AT) {
    for (const [k, w] of windows) {
      if (w.start < start) windows.delete(k);
    }
  }

  const current = windows.get(key);

  if (!current || current.start < start) {
    windows.set(key, { start, count: 1 });
    return true;
  }

  current.count += 1;
  return current.count <= SONG_SEARCH_LIMIT.limit;
}

export async function songSearchAllowance(
  rpc: Rpc,
  keyHash: string,
  now: number = Date.now(),
): Promise<Allowance> {
  try {
    const result = await rpc({
      p_bucket: SONG_SEARCH_LIMIT.bucket,
      p_key_hash: keyHash,
      p_limit: SONG_SEARCH_LIMIT.limit,
      p_window_seconds: SONG_SEARCH_WINDOW_SECONDS,
    });

    if (!result.error && typeof result.data === "boolean") {
      return { allowed: result.data, via: "database" };
    }
  } catch {
    // Fall through to the counter in memory.
  }

  return { allowed: memoryAllowance(keyHash, now), via: "memory" };
}

/** For tests only: forget every counter. */
export function resetSongSearchMemory(): void {
  windows.clear();
}
