/**
 * Fixed vocabularies for M2. These mirror the check constraints in
 * supabase/migrations/0006_profile_taste.sql — if one changes, change both.
 *
 * Safe to import from client components: no secrets, no server-only deps.
 */

export const GENRES = [
  "Afrobeats",
  "Amapiano",
  "Hip-hop",
  "R&B",
  "Gospel",
  "Highlife",
  "Alté",
] as const;

export type Genre = (typeof GENRES)[number];

export const INTENTS = [
  "friends",
  "jam_partners",
  "events",
  "network",
  "meet_someone",
] as const;

export type Intent = (typeof INTENTS)[number];

export const INTENT_LABELS: Record<Intent, string> = {
  friends: "Friends",
  jam_partners: "Jam partners",
  events: "Events",
  network: "Network",
  meet_someone: "Meet someone",
};

/**
 * The one intent that is not shown to other people unless they picked it too.
 *
 * It replaced 'open_to_more' in 0021, and the mutual-visibility rule came with
 * it: 'network' and the other three are shown freely. Named here rather than
 * compared inline so the matching code in M4 and the chip in TasteChips cannot
 * disagree about which intent the rule covers.
 */
export const MUTUAL_ONLY_INTENT: Intent = "meet_someone";

/**
 * Mirrors profiles_intents_max in 0006, which 0021 deliberately left at 4
 * while taking the list to five. Nobody can pick everything, so a filled
 * column always carries a preference rather than a shrug.
 */
export const MAX_INTENTS = 4;

/**
 * Mirrors profiles_genres_max in 0006.
 *
 * GENRES has exactly 7 entries, so this ceiling cannot be reached by tapping
 * and no screen shows a count against it. It exists so a server action has a
 * number to check rather than waiting for 23514, which is the same reason
 * MAX_INTENTS does — that one bites, this one is a backstop.
 */
export const MAX_GENRES = 7;

/** Three pins, matching pinned_songs_position check (1..3). */
export const MAX_PINNED_SONGS = 3;
export const MAX_DISPLAY_NAME = 40;
export const MAX_SONG_FIELD = 80;

/** Where a pin came from. Mirrors the check constraint in 0008. */
export const SONG_SOURCES = ["manual", "itunes"] as const;
export type SongSource = (typeof SONG_SOURCES)[number];

/**
 * Apple's trackId, stored as text. The bound lives in the regex inside
 * pinned_songs_source_consistent (0008) and in parseSongSource — this constant
 * is not used by either, so it is not exported. Kept as a note, not a value.
 */

/** Search tuning. */
export const SEARCH_DEBOUNCE_MS = 500;
export const SEARCH_MIN_CHARS = 3;
export const SEARCH_MAX_CHARS = 80;
export const SEARCH_RESULT_LIMIT = 8;
export const SEARCH_TIMEOUT_MS = 8000;

/**
 * The server fallback (src/app/api/song-search). Tried only after the browser's
 * own request to Apple fails the way an unreachable one does, a network failure
 * or our timeout. Its own, longer, timeout: it goes browser to us to Apple and
 * back.
 */
export const SONG_SEARCH_FALLBACK_PATH = "/api/song-search";
export const SEARCH_FALLBACK_TIMEOUT_MS = 10_000;

/**
 * After the fallback has WORKED once for a failed browser request, this tab goes
 * to the server first for this long, so every further search does not wait out a
 * request that is known to fail. In memory only, so a reload tries the browser
 * again.
 */
export const SEARCH_SERVER_FIRST_MS = 10 * 60_000;

/**
 * The per-member allowance on the fallback: check_rate_limit() bucket and
 * ceiling. The bucket name has to be on the list in 0033 (the guard in the
 * function AND the CHECK on signup_attempts.bucket) or the limiter raises.
 * Fifteen a minute is about what a member typing a few searches uses; the whole
 * app shares one address as far as Apple is concerned and Apple allows about
 * twenty a minute, so this is deliberately low.
 */
export const SONG_SEARCH_LIMIT = { bucket: "song_search", limit: 15 } as const;
export const SONG_SEARCH_WINDOW_SECONDS = 60;

/**
 * What POST /api/song-search answers, always as JSON. The status field is what
 * the browser reads; the HTTP status says the same thing for anything else.
 *
 *   ok            hits are the answer (possibly none)
 *   limited       this member is over their allowance (429)
 *   busy          Apple is throttling the app's address (503)
 *   error         anything else that went wrong on the server (502/503)
 *   unauthorized  not signed in (401); forbidden: not a member (403)
 *   bad_request   the term was missing, too short or the body was not JSON (400)
 */
export type SongSearchResponse =
  | { status: "ok"; hits: SearchHit[] }
  | {
      status:
        | "limited"
        | "busy"
        | "error"
        | "unauthorized"
        | "forbidden"
        | "bad_request";
      /**
       * WHY, in a fixed vocabulary (member, route, upstream_unreachable,
       * upstream_http_<status>, upstream_parse, upstream_busy, unexpected),
       * so that a failure on somebody's phone can be told apart from the
       * browser's Sentry event alone. Never the term, never an error message,
       * never anything from Apple's body.
       */
      reason?: string;
    };

/**
 * Apple throttles per IP and starts answering 403/429. When that happens the
 * search box goes quiet for a while instead of hammering a service that has
 * already said no, and the person is pointed at manual entry.
 */
export const SEARCH_BUSY_PAUSE_MS = 30_000;
export const SEARCH_BUSY_MESSAGE = "Search is busy right now, type it in instead";

/**
 * Session-scoped result cache: identical search terms never hit Apple twice.
 * Lives in module scope so it survives re-renders and remounts of the search
 * box, but not a page reload — long enough to be useful, short enough that a
 * stale entry can't outlive the tab.
 */
export const searchCache = new Map<string, SearchHit[]>();

export type SearchHit = { id: string; title: string; artist: string };

export function isSongSource(value: unknown): value is SongSource {
  return typeof value === "string" && (SONG_SOURCES as readonly string[]).includes(value);
}

export function isGenre(value: unknown): value is Genre {
  return typeof value === "string" && (GENRES as readonly string[]).includes(value);
}

export function isIntent(value: unknown): value is Intent {
  return typeof value === "string" && (INTENTS as readonly string[]).includes(value);
}

