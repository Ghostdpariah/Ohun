/**
 * Track vocabulary and upload constants for M3a.
 *
 * The genre list mirrors the check constraint in
 * supabase/migrations/0009_artists_tracks.sql — if one changes, change both.
 * "Other" exists for tracks only: the profile vocabulary in 0006 does not
 * have it.
 *
 * Safe to import from client components: no secrets, no server-only deps.
 */

export const TRACK_GENRES = [
  "Afrobeats",
  "Amapiano",
  "Hip-hop",
  "R&B",
  "Gospel",
  "Highlife",
  "Alté",
  "Other",
] as const;

export type TrackGenre = (typeof TRACK_GENRES)[number];

export const MAX_TRACK_TITLE = 80;
export const MAX_AUDIO_BYTES = 10_485_760; // 10 MB — matches 0009 check + bucket limit
export const MAX_COVER_BYTES = 1_048_576; // 1 MB — matches covers bucket limit

/**
 * Largest source image we will even try to decode. Well above the 1 MB the
 * bucket accepts, because the 1 MB applies to the re-encoded WebP, not the
 * file the person picked. Anything beyond this is refused before decoding
 * rather than after, so a 60 MP phone photo cannot hang the tab.
 */
export const MAX_COVER_SOURCE_BYTES = 15_728_640; // 15 MB

/*
 * There is deliberately no MAX_PUBLISHED_TRACKS. The per-artist cap of five
 * was dropped in 0026, trigger and function together, so an artist publishes
 * as many tracks as they like and 10 MB a file is the only ceiling left. See
 * docs/POST_BETA.md for the rate limit that replaces it at scale.
 */

/**
 * Save and follow limits. Mirrors enforce_saved_track_limit() and
 * enforce_follow_limit() in 0011. The client uses these to say "you are at the
 * limit" instead of letting the write fail with a raised exception.
 */
export const MAX_SAVES = 500;
export const MAX_FOLLOWS = 200;

/**
 * Seconds of playback before a play is reported. The brief says 30 seconds or
 * the end of the track, whichever comes first; record_play() (0012) then
 * ignores repeats inside 30 minutes. Wall-clock while playing, not media
 * position, so seeking around does not inflate the count.
 */
export const PLAY_COUNT_AFTER_SECONDS = 30;

/**
 * The duplicate window inside record_play() (0012), mirrored on the client.
 *
 * The player remembers which tracks it has reported so it does not call the
 * function for nothing. After this long, that memory is stale — the database
 * would accept a new row — so the player forgets the track and lets a replay
 * be counted again.
 */
export const PLAY_REPORT_WINDOW_MS = 30 * 60 * 1000;

/** How long a failed save/follow message stays on screen. */
export const ENGAGEMENT_ERROR_MS = 4000;

/** Cover resize targets, in CSS pixels. */
export const COVER_FULL_PX = 1024;
export const COVER_THUMB_PX = 192;

/** Signed URL lifetime in seconds. Matches the route handler's createSignedUrl call. */
export const SIGNED_URL_SECONDS = 3600;

/**
 * Explicit contentType per extension, derived from the file name — never
 * File.type. The browser takes File.type from the OS association, which a
 * caller controls, and storage does not sniff the bytes. The upload code
 * always passes one of these.
 */
const AUDIO_CONTENT_TYPES: Record<string, string> = {
  ".mp3": "audio/mpeg",
  ".m4a": "audio/mp4",
};

const COVER_CONTENT_TYPE = "image/webp";

/**
 * Returns the contentType for an audio file name, or null if the extension
 * is not allowed. The same map is used by the storage insert policy and by
 * publish_track()'s mimetype check, so a mismatch here is caught downstream.
 */
export function audioContentType(fileName: string): string | null {
  const lower = fileName.toLowerCase();
  for (const [ext, type] of Object.entries(AUDIO_CONTENT_TYPES)) {
    if (lower.endsWith(ext)) return type;
  }
  return null;
}

/** Always image/webp — covers are re-encoded in the browser. */
export function coverContentType(): string {
  return COVER_CONTENT_TYPE;
}

/**
 * The extension to use for the storage object name. Derived from the
 * contentType, not the original file name, so a .wav renamed to .mp3 still
 * gets .mp3 (and is then rejected by the mimetype check in publish_track).
 */
export function audioExtension(contentType: string): string | null {
  switch (contentType) {
    case "audio/mpeg":
      return ".mp3";
    case "audio/mp4":
      return ".m4a";
    default:
      return null;
  }
}

export function isTrackGenre(value: unknown): value is TrackGenre {
  return (
    typeof value === "string" &&
    (TRACK_GENRES as readonly string[]).includes(value)
  );
}
