import {
  SEARCH_MAX_CHARS,
  SEARCH_RESULT_LIMIT,
  type SearchHit,
} from "@/lib/profile/constants";

/**
 * Apple's song search: the address, the answer and the search term, shared by the
 * browser (which asks Apple itself) and the server fallback (src/app/api/song-search)
 * so the two cannot drift apart.
 *
 * Pure and dependency-free: no server-only import, so a client component can use it.
 *
 * Only trackName, artistName and trackId are read. artworkUrl* and previewUrl are
 * deliberately never touched: no Apple artwork or audio is displayed or stored.
 */

/** Everything but the term is fixed, which is what makes the fallback not an open proxy. */
export function buildItunesUrl(term: string): string {
  const params = new URLSearchParams({
    media: "music",
    entity: "song",
    limit: String(SEARCH_RESULT_LIMIT),
    country: "NG",
    term,
  });

  return `https://itunes.apple.com/search?${params.toString()}`;
}

/** Apple's answer reduced to the three fields the app keeps. */
export function toSearchHits(payload: unknown): SearchHit[] {
  const results = (payload as { results?: unknown } | null)?.results;
  if (!Array.isArray(results)) return [];

  const hits: SearchHit[] = [];

  for (const item of results) {
    const row = item as Record<string, unknown>;
    const { trackId, trackName, artistName } = row;

    if (typeof trackId !== "number" && typeof trackId !== "string") continue;
    if (typeof trackName !== "string" || typeof artistName !== "string") continue;
    if (!trackName.trim() || !artistName.trim()) continue;

    hits.push({ id: String(trackId), title: trackName, artist: artistName });
  }

  return hits;
}

/**
 * The hits in one of OUR OWN answers, or null if the body is not the shape the
 * route sends. The browser does not trust a response just because it came from
 * the app: a captive portal can answer too.
 */
export function parseServerHits(payload: unknown): SearchHit[] | null {
  const hits = (payload as { hits?: unknown } | null)?.hits;
  if (!Array.isArray(hits)) return null;

  const out: SearchHit[] = [];

  for (const item of hits) {
    const row = item as Record<string, unknown> | null;
    if (!row) return null;

    const { id, title, artist } = row;
    if (typeof id !== "string" || typeof title !== "string") return null;
    if (typeof artist !== "string") return null;

    out.push({ id, title, artist });
  }

  return out;
}

/**
 * The term as it will be searched AND as it will be cached: control characters
 * become spaces, whitespace is collapsed, case is dropped and the length is
 * capped. "Burna  Boy" and "burna boy" are the same search and the same cache
 * entry, in the browser and on the server.
 */
export function normaliseSongTerm(term: string): string {
  return (
    term
      // eslint-disable-next-line no-control-regex -- control characters are the point
      .replace(/[\u0000-\u001f\u007f]+/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .toLowerCase()
      .slice(0, SEARCH_MAX_CHARS)
      .trim()
  );
}
