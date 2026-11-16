"use server";

import { logServerError } from "@/lib/log";
import { searchCatalogue } from "@/lib/search/queries";
import type { SearchResult } from "@/lib/search/constants";

/**
 * The one call the search screen makes as somebody types.
 *
 * A server action is as reachable as any URL, so it checks its own input: a
 * non-string, a too-short or an over-long term is cleaned or refused inside
 * searchCatalogue() before it reaches the database, and the database decides
 * what a member may see either way (RLS on tracks and artists). It is a read,
 * so it is safe to repeat.
 *
 * Must stay async-only: a "use server" file turns every export into an endpoint.
 */
export async function searchSongsAndArtists(
  term: string,
): Promise<SearchResult> {
  try {
    return await searchCatalogue(term);
  } catch (error) {
    // The screen shows its error line. Nothing here may throw into the
    // client, and the term is deliberately not logged.
    logServerError("search:action", {
      message: error instanceof Error ? error.message : "unknown",
    });
    return { status: "error" };
  }
}
