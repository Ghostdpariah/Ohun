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

/**
 * A profile created within this window that still carries the generated name is
 * treated as mid-onboarding: the name editor opens by itself.
 */
export const FRESH_PROFILE_WINDOW_MINUTES = 10;
export const DEFAULT_DISPLAY_NAME = "New listener";

export function isGenre(value: unknown): value is Genre {
  return typeof value === "string" && (GENRES as readonly string[]).includes(value);
}

export function isIntent(value: unknown): value is Intent {
  return typeof value === "string" && (INTENTS as readonly string[]).includes(value);
}

export function isPhotoVisibility(value: unknown): value is PhotoVisibility {
  return value === "matches" || value === "everyone";
}
