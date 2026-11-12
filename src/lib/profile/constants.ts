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

export const PHOTO_VISIBILITY_OPTIONS = [
  { value: "matches", label: "Matches only" },
  { value: "everyone", label: "Everyone on campus" },
] as const;

export type PhotoVisibility =
  (typeof PHOTO_VISIBILITY_OPTIONS)[number]["value"];

export const PHOTO_VISIBILITY_LABELS: Record<PhotoVisibility, string> = {
  matches: "Matches only",
  everyone: "Everyone on campus",
};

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
export const SEARCH_RESULT_LIMIT = 8;
export const SEARCH_TIMEOUT_MS = 8000;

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

export function isPhotoVisibility(value: unknown): value is PhotoVisibility {
  return value === "matches" || value === "everyone";
}
