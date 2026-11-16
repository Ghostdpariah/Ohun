import type { ApplicationStatus } from "@/lib/artists/constants";

/**
 * What the "make music" button and row say, and where they go, for each of the
 * four things a member can be.
 *
 *   an approved artist          Upload a track                    /upload
 *   an application open         Your artist application is        /become-artist
 *                               being reviewed                    (which shows the status)
 *   never applied, or declined  Make music? Become an artist      /become-artist
 *                               on Ohun                           (a declined member can reapply)
 *
 * Decided the way /become-artist decides, and for the same reason: "an artist" is
 * is_artist(), not an approved application, so somebody made an artist by hand
 * has no application and is still an artist, and an approved application with no
 * artists row falls through to the form (they are free to apply again).
 *
 * Read from my_roles() (src/lib/artists/applications.ts), the call Settings and
 * every role-dependent row already make, so this adds no SQL. It is navigation
 * and not a lock: /upload and apply_to_be_artist() enforce who may do what.
 *
 * Pure, so it can be run without a database.
 */
export type ArtistCta = {
  kind: "upload" | "become" | "pending";
  label: string;
  href: string;
};

export const UPLOAD_CTA: ArtistCta = {
  kind: "upload",
  label: "Upload a track",
  href: "/upload",
};

const BECOME_CTA: ArtistCta = {
  kind: "become",
  label: "Make music? Become an artist on Ohun",
  href: "/become-artist",
};

const PENDING_CTA: ArtistCta = {
  kind: "pending",
  label: "Your artist application is being reviewed",
  href: "/become-artist",
};

export function artistCta(roles: {
  isArtist: boolean;
  applicationStatus: ApplicationStatus | null;
}): ArtistCta {
  if (roles.isArtist) return UPLOAD_CTA;
  if (roles.applicationStatus === "pending") return PENDING_CTA;

  // Never applied, declined, or approved with no artists row: all of them are
  // shown the way to apply, and /become-artist says which it is.
  return BECOME_CTA;
}
