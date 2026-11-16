import "server-only";

import { unstable_cache } from "next/cache";
import type { SearchHit } from "@/lib/profile/constants";
import { buildItunesUrl, toSearchHits } from "@/lib/profile/itunes";

/**
 * The server's own question to Apple, for the fallback route.
 *
 * Three things protect the one shared allowance (Apple throttles per address,
 * at about twenty a minute, and every member who reaches this shares the
 * server's):
 *
 *   1. A shared cache keyed on the normalised term. unstable_cache is Next's
 *      Data Cache: on Vercel it is shared by every instance and survives
 *      deploys, so a term somebody searched is answered for a day without
 *      troubling Apple, and the popular terms (a trending artist, a song
 *      everybody is looking for) are exactly the ones asked for most. The term
 *      is the cache key (it is the function's argument), so it must already be
 *      normalised: the route does that.
 *   2. One question at a time per term, per instance. Ten members searching the
 *      same new song in the same second would otherwise be ten questions.
 *   3. Backing off. When Apple answers 403 or 429, this instance stops asking
 *      for a while instead of earning more of them, and says "busy".
 *
 * Only a successful answer is ever cached: a thrown error is not stored.
 *
 * NOT checked here: that the cache is shared across instances. That is how
 * Vercel's Data Cache is documented, and cannot be seen from a laptop.
 */

const UPSTREAM_TIMEOUT_MS = 6000;
const CACHE_SECONDS = 60 * 60 * 24;
const BUSY_PAUSE_MS = 30_000;

class UpstreamBusy extends Error {}
class UpstreamFailed extends Error {}

// Per instance, and that is enough: the point is to stop THIS instance from
// piling on once Apple has said no.
let busyUntil = 0;

async function askApple(term: string): Promise<SearchHit[]> {
  if (Date.now() < busyUntil) throw new UpstreamBusy("upstream_backing_off");

  let response: Response;

  try {
    response = await fetch(buildItunesUrl(term), {
      signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
      headers: { accept: "application/json" },
    });
  } catch {
    throw new UpstreamFailed("upstream_unreachable");
  }

  if (response.status === 403 || response.status === 429) {
    busyUntil = Date.now() + BUSY_PAUSE_MS;
    throw new UpstreamBusy(`upstream_busy_${response.status}`);
  }

  if (!response.ok) throw new UpstreamFailed(`upstream_http_${response.status}`);

  let payload: unknown;

  try {
    payload = await response.json();
  } catch {
    throw new UpstreamFailed("upstream_parse");
  }

  return toSearchHits(payload);
}

const cachedSearch = unstable_cache(askApple, ["itunes-song-search-v1"], {
  revalidate: CACHE_SECONDS,
});

const inFlight = new Map<string, Promise<SearchHit[]>>();

export type ServerSearchResult =
  | { status: "ok"; hits: SearchHit[] }
  | { status: "busy"; reason: string }
  | { status: "error"; reason: string };

/** `term` must already be normalised (normaliseSongTerm). */
export async function searchSongsViaServer(
  term: string,
): Promise<ServerSearchResult> {
  let pending = inFlight.get(term);

  if (!pending) {
    pending = cachedSearch(term).finally(() => inFlight.delete(term));
    inFlight.set(term, pending);
  }

  try {
    return { status: "ok", hits: await pending };
  } catch (error) {
    if (error instanceof UpstreamBusy) {
      return { status: "busy", reason: error.message };
    }

    // The reason is a fixed word or an HTTP status, never the term and never
    // anything from the response body (see SongSearchResponse).
    return {
      status: "error",
      reason: error instanceof UpstreamFailed ? error.message : "unexpected",
    };
  }
}
