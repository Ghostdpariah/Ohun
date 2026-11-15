import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { signedAvatarUrls } from "@/lib/profile/photo";
import {
  PHOTO_SLOTS,
  TAKEN_DOWN_VISIBILITY,
  isSlotVisibility,
  type SlotVisibility,
} from "@/lib/profile/photo-slots";

/**
 * The caller's own photo grid, read through my_photos() (0022).
 *
 * profile_photos has no client grants at all, so there is no select to write
 * here and no policy to rely on: the function is the only door, and it is
 * scoped to auth.uid() with no argument that could point it elsewhere.
 *
 * Note the column name. my_photos() returns the slot number as `slot`, not
 * `position`: `position` is a col_name_keyword and cannot name a returns-table
 * output. The table column is still `position`; only this one API differs.
 */

export type DbError = { code: string; message: string };

export type Result<T> =
  | { status: "ok"; data: T }
  | { status: "error"; error: DbError };

export type PhotoSlot = {
  slot: number;
  /** The storage key. Never sent to a client — `url` is. */
  path: string;
  visibility: SlotVisibility;
  /** Taken down after a report (0030): frozen, and never signed. */
  takenDown: boolean;
  /** Short-lived, or null when signing was refused or failed. */
  url: string | null;
};

/** Six entries, index 0 being slot 1. A null is an empty slot. */
export type PhotoGrid = (PhotoSlot | null)[];

type MyPhotoRow = {
  slot: number;
  path: string;
  visibility: string;
  created_at: string;
};

export async function getMyPhotos(): Promise<Result<PhotoGrid>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("my_photos");

  if (error) {
    logServerError("photos:my_photos", error);
    return {
      status: "error",
      error: {
        code: error.code ?? "unknown",
        message: error.message ?? "no message",
      },
    };
  }

  const rows = (data ?? []) as MyPhotoRow[];

  // Signed in one batch, before the grid is assembled: six slots would
  // otherwise be six round trips on every render. A photo taken down after a
  // report is not signed: the slot says so instead of showing it.
  const urls = await signedAvatarUrls(
    rows
      .filter((row) => row.visibility !== TAKEN_DOWN_VISIBILITY)
      .map((row) => row.path),
  );

  const grid: PhotoGrid = Array.from({ length: PHOTO_SLOTS }, () => null);

  for (const row of rows) {
    // Out of range should be impossible — profile_photos_position_range is a
    // check constraint — so this is not defensive so much as a refusal to
    // write past the end of the array if it ever is.
    if (row.slot < 1 || row.slot > PHOTO_SLOTS) continue;

    const takenDown = row.visibility === TAKEN_DOWN_VISIBILITY;

    grid[row.slot - 1] = {
      slot: row.slot,
      path: row.path,
      takenDown,
      // The column is constrained, so an unknown value means the vocabulary
      // moved and this file did not. Falling back to the most restrictive
      // setting is the only safe direction to be wrong in.
      visibility: isSlotVisibility(row.visibility) ? row.visibility : "hidden",
      url: takenDown ? null : (urls.get(row.path) ?? null),
    };
  }

  return { status: "ok", data: grid };
}

/** Slot 1, for the places that show one avatar. Null when it is empty. */
export function primaryPhoto(grid: PhotoGrid): PhotoSlot | null {
  return grid[0] ?? null;
}
