import type { PlayerTrack } from "@/components/player/queue";

/**
 * Search: the numbers, the shapes and the one function that turns what a person
 * typed into something safe to hand to the database.
 *
 * A shared module on purpose. The screen (a client component) and the server
 * action both need the limits, and a "use server" file may export only async
 * functions, so nothing here can live there.
 */

/** Fewer characters than this and the screen does not ask. */
export const SEARCH_MIN_LENGTH = 2;

/** The input's maxLength, and the most the server will look at. */
export const SEARCH_MAX_LENGTH = 64;

/** Songs and artists are each capped at this many rows. */
export const SEARCH_LIMIT = 20;

/** How long the screen waits after the last keystroke before asking. */
export const SEARCH_DEBOUNCE_MS = 250;

/**
 * More artists are read than are shown. The songs by an artist whose name
 * matches come from this list, so it is wider than the 20 on screen: a short
 * term like "ay" can match dozens of artists, and cutting at 20 here would
 * silently drop the songs of the 21st.
 */
export const SEARCH_ARTIST_POOL = 50;

/**
 * What a search answers with. A song is the player's own track shape, so one
 * list serves both the row (play, save, report) and the queue the player walks.
 * Nothing in it is a storage path: covers are already public URLs.
 */
export type SearchSong = PlayerTrack;

export type SearchArtist = {
  id: string;
  artist_name: string;
};

export type SearchResult =
  | { status: "ok"; songs: SearchSong[]; artists: SearchArtist[] }
  | { status: "error" };

/**
 * The term as it will be searched, or null when it is too short to search.
 *
 * Trims, collapses runs of whitespace, drops control characters and cuts to the
 * maximum, so "  a\tb " and "a b" are the same search and the same cache key.
 * Length is counted after the clean-up: two spaces and a letter is one letter.
 */
export function normaliseSearchTerm(raw: unknown): string | null {
  if (typeof raw !== "string") return null;

  const term = raw
    // eslint-disable-next-line no-control-regex -- control characters are the point
    .replace(/[\u0000-\u001f\u007f]+/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, SEARCH_MAX_LENGTH)
    .trim();

  return [...term].length >= SEARCH_MIN_LENGTH ? term : null;
}

/**
 * A normalised term as an ILIKE pattern that means "contains this text".
 *
 * % and _ are wildcards in LIKE and backslash is its escape character, so each
 * is escaped, and what somebody types is matched as text: "100%" finds "100%",
 * not everything that starts with 100.
 *
 * `*` needs separate care. PostgREST, which sits between the app and Postgres,
 * rewrites every `*` in a like/ilike value to `%`, so an escaped `\*` would
 * still arrive as a wildcard. It becomes `_` instead, which matches exactly one
 * character, and that character can be the asterisk itself.
 */
export function likePattern(term: string): string {
  const escaped = term
    .replace(/\\/g, "\\\\")
    .replace(/%/g, "\\%")
    .replace(/_/g, "\\_")
    .replace(/\*/g, "_");

  return `%${escaped}%`;
}
