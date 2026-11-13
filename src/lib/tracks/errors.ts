/**
 * Maps database and upload failures to plain copy a person can act on.
 *
 * publish_track() raises exceptions whose MESSAGE is the machine code (e.g.
 * 'not_an_artist'). We match on that message rather than on SQLSTATE because
 * one SQLSTATE covers several distinct failures inside the function — P0007 is
 * both audio_size_invalid and audio_type_invalid — so the code alone cannot
 * tell them apart. The message can, because it is the code.
 *
 * Each message is actionable: it says what went wrong and what to do next,
 * never just "something went wrong".
 */

const PUBLISH_MESSAGES: Record<string, string> = {
  not_an_artist:
    "You need to be an artist to upload. Apply at /become-artist.",
  rights_not_confirmed:
    "Please confirm you made or have permission to share this track.",
  audio_size_invalid:
    "That audio file is too large. Keep it under 10 MB.",
  // Deliberately worded around what was actually checked. publish_track()
  // compares the Content-Type the browser declared against audio/mpeg and
  // audio/mp4 — it does not decode the file, so it cannot know the bytes are
  // an MP3. Saying "that file is not an MP3" would claim a check that did not
  // happen; "we couldn't confirm" is the honest version.
  audio_type_invalid:
    "We couldn't confirm that file is an MP3 or M4A. Re-export it and try again.",
  audio_object_missing:
    "The audio file did not arrive. Try uploading again.",
  cover_object_missing:
    "The cover image did not arrive. Try uploading again.",
  // Same distinction: this is the declared type of the uploaded object, not a
  // decode of the image.
  cover_type_invalid:
    "We couldn't confirm that cover is a WebP image. Try uploading it again.",
  // No track_limit_reached. 0026 dropped the trigger that raised it, so the
  // code is unraisable and P0005 is retired rather than reused.
  path_outside_artist_folder:
    "The file was uploaded to the wrong location. Try again.",
  bad_audio_path:
    "The audio file name is not valid. Try again.",
  bad_cover_path:
    "The cover image name is not valid. Try again.",
  cover_pair_incomplete:
    "The cover upload was incomplete. Try again.",
  not_signed_in:
    "Your session expired. Sign in again.",
};

/** Fallback when the error matches no known code. */
export const UNKNOWN_ERROR =
  "We could not publish that track. Try again, and if it keeps happening, tell an admin.";

/**
 * Check-constraint violations that can be explained to the person.
 *
 * 23505 (unique_violation) is deliberately absent. `tracks` has no unique
 * constraint a publish can hit — the only unique index in this area is on
 * artists.artist_name, which no upload writes — so a 23505 arriving here is a
 * fault rather than a mistake the person made, and falls through to the
 * generic fallback instead of blaming their title.
 */
const CONSTRAINT_MESSAGES: Record<string, string> = {
  "23514": "That value is not allowed.",
};

/**
 * Returns the plain message for a publish_track() error, or the fallback.
 */
export function messageForPublishError(error: {
  code?: string | null;
  message?: string;
}): string {
  const msg = error.message ?? "";

  for (const [key, text] of Object.entries(PUBLISH_MESSAGES)) {
    if (msg.includes(key)) return text;
  }

  // Constraint violations come through with their SQLSTATE code intact.
  if (error.code && error.code in CONSTRAINT_MESSAGES) {
    return CONSTRAINT_MESSAGES[error.code];
  }

  return UNKNOWN_ERROR;
}

// ---------------------------------------------------------------------------
// Upload screen: ?error= codes
//
// The remove action redirects back to /upload with a fixed code, never with a
// message. A free-text parameter would let anyone craft a link that renders
// arbitrary copy inside the app's own error banner, and would mean the page
// had to decode and trust it. Codes are a closed set: an unknown one renders
// nothing at all.
// ---------------------------------------------------------------------------

export const UPLOAD_ERROR_MESSAGES = {
  bad_request: "That track could not be identified. Reload and try again.",
  not_artist: "You need to be an artist to remove a track.",
  track_not_found: "That track is not yours or no longer exists.",
  session_expired: "Your session expired. Sign in again.",
  remove_failed: "We could not remove that track. Try again.",
} as const;

export type UploadErrorCode = keyof typeof UPLOAD_ERROR_MESSAGES;

/** True only for a code in the map — everything else is ignored by the page. */
export function isUploadErrorCode(
  value: string | undefined,
): value is UploadErrorCode {
  return Boolean(value && value in UPLOAD_ERROR_MESSAGES);
}

/**
 * Maps a remove_my_track() error onto a code the page knows.
 * The function raises 'not_an_artist', 'track_not_found' or 'not_signed_in'.
 */
export function codeForRemoveError(error: {
  message?: string;
}): UploadErrorCode {
  const msg = error.message ?? "";

  if (msg.includes("not_an_artist")) return "not_artist";
  if (msg.includes("track_not_found")) return "track_not_found";
  if (msg.includes("not_signed_in")) return "session_expired";

  return "remove_failed";
}
