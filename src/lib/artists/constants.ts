/**
 * Artist application constants, shared by the server and the browser.
 *
 * Client-safe by design: the apply form is a client component and needs the
 * name limit and the field names. No "server-only", no imports.
 *
 * Nothing here is a security boundary. artist_applications_name_length and
 * artist_applications_status_known are the authority, apply_to_be_artist()
 * checks every value again, and public.artists has the same three name checks
 * a second time — these exist so a form can refuse an obviously bad value
 * without a round trip, and so one set of field names is used at both ends.
 */

/**
 * Mirrors artist_applications_name_length AND artists_name_length (0009), which
 * are deliberately the same number. A name this table would accept and the
 * artists table would refuse is an application that could never be approved.
 */
export const MAX_ARTIST_NAME = 40;

/** Mirrors artist_applications_status_known. */
export const APPLICATION_STATUSES = ["pending", "approved", "declined"] as const;

export type ApplicationStatus = (typeof APPLICATION_STATUSES)[number];

export function isApplicationStatus(value: unknown): value is ApplicationStatus {
  return (
    typeof value === "string" &&
    (APPLICATION_STATUSES as readonly string[]).includes(value)
  );
}

/**
 * The apply form's field names, in one place for the same reason JOIN_FIELDS
 * exists: the form writes them and the action reads them, and a typo in either
 * half is a silently empty value rather than an error.
 */
export const APPLY_FIELDS = {
  artistName: "artist_name",
  rightsConfirmed: "rights_confirmed",
} as const;
