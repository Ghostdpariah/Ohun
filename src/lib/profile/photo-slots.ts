/**
 * The six photo slots and their visibility, mirroring 0022.
 *
 * Client-safe by design: the grid, each slot and the onboarding step are all
 * client components and every one of them needs this. No "server-only", no
 * imports at all.
 *
 * Nothing here is a security boundary. profile_photos_position_range and
 * profile_photos_visibility_known are the authority, and the four functions in
 * 0022 check every value again — these exist so a form can refuse an obviously
 * bad value without a round trip, and so one list of labels is used everywhere.
 */

/** Mirrors profile_photos_position_range: `position between 1 and 6`. */
export const PHOTO_SLOTS = 6;

/** 1 to 6, for rendering the grid. */
export const PHOTO_SLOT_NUMBERS: readonly number[] = Array.from(
  { length: PHOTO_SLOTS },
  (_, index) => index + 1,
);

/**
 * Slot 1 is the primary: the nav avatar and the artist page.
 *
 * It is not special in the database. An artist may restrict it like any other
 * slot, artist_photo_path() then returns null, and the artist page shows an
 * initial — a rule forbidding that was written and dropped in 0022 because it
 * stopped one of four ways to reach the same state.
 */
export const PRIMARY_SLOT = 1;

/**
 * Mirrors profile_photos_visibility_known.
 *
 * The ORDER IS THE CYCLE. The inline control taps through this array and wraps,
 * so everyone -> matches -> hidden -> everyone. Reordering this changes the
 * control's behaviour, which is why nextVisibility() reads the array rather
 * than hard-coding the sequence a second time.
 */
export const SLOT_VISIBILITIES = ["everyone", "matches", "hidden"] as const;

export type SlotVisibility = (typeof SLOT_VISIBILITIES)[number];

/**
 * The fourth value profile_photos.visibility can hold (0030), set only by a
 * manager's take_down_photo() and cleared only by an admin's reverse_takedown().
 *
 * It is NOT in SLOT_VISIBILITIES, and must not be: that array is the cycle the
 * inline control taps through, and nobody can choose this one. It means the slot
 * is frozen. A reader that meets it turns it into `takenDown` on the slot and
 * never into a SlotVisibility.
 */
export const TAKEN_DOWN_VISIBILITY = "taken_down";

/** Mirrors the column default in 0022. */
export const DEFAULT_SLOT_VISIBILITY: SlotVisibility = "everyone";

export const SLOT_VISIBILITY_LABELS: Record<SlotVisibility, string> = {
  everyone: "Everyone",
  matches: "Matches only",
  hidden: "Hidden",
};

/**
 * What each setting actually means today, for the line under the control.
 *
 * "Matches only" is honest about being a promise rather than a feature:
 * matching does not exist yet, so can_view_photo() resolves it to owner-only.
 * Saying "nobody yet" is better than implying an audience that cannot exist.
 */
export const SLOT_VISIBILITY_HINTS: Record<SlotVisibility, string> = {
  everyone: "Any member can see this.",
  matches: "Nobody yet — matches land later. Only you can see it for now.",
  hidden: "Only you.",
};

/**
 * One filled slot, as a client component is allowed to see it.
 *
 * The storage path is deliberately absent. photos.ts reads it, signs it and
 * drops it; PhotoGrid is where that happens for the profile screen. A client
 * never needs the key and a signed URL expires, so this is the only shape that
 * crosses the boundary.
 */
export type SlotPhoto = {
  /** Short-lived signed URL, or null when signing was refused or failed. */
  url: string | null;
  visibility: SlotVisibility;
  /**
   * Taken down after a report (0030). The slot is frozen: no replace, no remove,
   * no visibility control, and `url` is null because there is nothing to show.
   * `visibility` is then "hidden", which is true of what everybody else sees and
   * is never offered as a choice.
   */
  takenDown?: boolean;
};

export function isSlotVisibility(value: unknown): value is SlotVisibility {
  return (
    typeof value === "string" &&
    (SLOT_VISIBILITIES as readonly string[]).includes(value)
  );
}

export function isPhotoSlot(value: unknown): value is number {
  return (
    typeof value === "number" &&
    Number.isInteger(value) &&
    value >= 1 &&
    value <= PHOTO_SLOTS
  );
}

/** The next setting in the cycle, wrapping at the end. */
export function nextVisibility(current: SlotVisibility): SlotVisibility {
  const index = SLOT_VISIBILITIES.indexOf(current);

  // An unrecognised value cycles to the first rather than throwing: this runs
  // on a tap, and a stale value from an older page should move the control
  // somewhere sensible rather than break it.
  if (index < 0) return SLOT_VISIBILITIES[0];

  return SLOT_VISIBILITIES[(index + 1) % SLOT_VISIBILITIES.length];
}
