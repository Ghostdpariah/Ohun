/**
 * Error copy for the profile editor, shared by the server actions and the page
 * banner. Codes travel in the URL (for plain form actions); messages live here
 * so there is one wording per failure.
 */
export const PROFILE_ERROR_MESSAGES = {
  save_failed: "We could not save that just now. Try again.",
  not_allowed: "That value is not allowed.",
  session_expired: "Your session expired. Sign in again.",
  slot_taken: "You already have a song in that slot. Try again.",
  song_missing: "That song is no longer on your profile. Reload and try again.",
  too_many_songs: "You can pin at most 3 songs. Replace one instead.",
  // Five chips, a ceiling of four (profiles_intents_max, kept at 4 by 0021).
  // The generic not_allowed used to cover this, and "that value is not
  // allowed" is not an answer to "why did my tap do nothing".
  too_many_intents:
    "You can pick at most 4. Tap one you have already chosen to swap it out.",
  // The floor, not the ceiling. The intents gate in src/proxy.ts holds anybody
  // with an empty array on the taste step, so letting the last one be removed
  // would drop somebody straight back into onboarding from their own profile.
  need_one_intent: "Pick at least one. Swap this for another instead.",
  // Unreachable by tapping: profiles_genres_max allows 7 and there are exactly
  // 7 genres. A backstop for a payload that did not come from the screen.
  too_many_genres: "That is more genres than the list has.",
  permission: "You do not have permission to change that.",
} as const;

export type ProfileErrorCode = keyof typeof PROFILE_ERROR_MESSAGES;

export function isProfileErrorCode(
  value: string | undefined,
): value is ProfileErrorCode {
  return Boolean(value && value in PROFILE_ERROR_MESSAGES);
}
