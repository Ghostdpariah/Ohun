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
  "open_to_more",
] as const;

export type Intent = (typeof INTENTS)[number];

export const INTENT_LABELS: Record<Intent, string> = {
  friends: "Friends",
  jam_partners: "Jam partners",
  events: "Events",
  open_to_more: "Open to something more",
};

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

/** Apple's trackId, stored as text. */
export const MAX_SOURCE_ID = 40;

/** Search tuning. Debounce is specified; the rest is presentation. */
export const SEARCH_DEBOUNCE_MS = 400;
export const SEARCH_MIN_CHARS = 2;
export const SEARCH_RESULT_LIMIT = 8;
export const SEARCH_TIMEOUT_MS = 8000;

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
