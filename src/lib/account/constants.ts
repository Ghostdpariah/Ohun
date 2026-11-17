/**
 * Shared by the delete-account page, its form and its action. No "server-only" and
 * no "use server": the form is a client component, and a "use server" file may
 * export only async functions (docs/SECURITY.md lessons 5 and 9).
 */

/** The word the member types. The database requires exactly this too (0036). */
export const DELETE_CONFIRM_WORD = "DELETE";

export const DELETE_FIELDS = {
  confirm: "confirm",
} as const;

/**
 * Every bucket a member can own files in, each under a folder named after their id:
 * profile photos (avatars), an artist's audio, and an artist's covers and thumbnails.
 * A fourth bucket would have to be added here or its files would outlive the account.
 */
export const MEMBER_BUCKETS = ["avatars", "audio", "covers"] as const;

export type MemberBucket = (typeof MEMBER_BUCKETS)[number];
