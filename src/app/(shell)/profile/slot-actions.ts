"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import {
  AVATAR_BUCKET,
  photoErrorMessage,
  type PhotoActionResult,
} from "@/lib/profile/photo-shared";
import {
  isPhotoSlot,
  isSlotVisibility,
  type SlotVisibility,
} from "@/lib/profile/photo-slots";

/**
 * Server actions for the six photo slots (0022).
 *
 * The browser uploads the bytes straight to storage and these are the only
 * things that touch profile_photos. They are where the ordering lives, and the
 * ordering is the whole point:
 *
 *   replace  upload -> set_photo_slot -> delete the displaced object
 *   remove   clear_photo_slot -> delete the object
 *
 * Database first, storage second, always. Deleting the object first and then
 * failing the call would leave a slot pointing at a file that is gone, which
 * is the one state nothing in the app can recover from.
 *
 * These live alongside 0013's setMyPhoto/clearMyPhoto in photo-actions.ts,
 * which still write the old single-column model. Both work during the
 * transition; a later landing removes the old pair once nothing calls them.
 *
 * NO PATH IS EVER SENT FROM THE BROWSER. set_photo_slot takes the photo's
 * uuid and builds the key from the caller's own id, so a client cannot record
 * an object belonging to somebody else even by trying.
 */

/** Removes an object the database has already stopped pointing at. */
async function deleteObject(
  supabase: Awaited<ReturnType<typeof createClient>>,
  path: string | null,
): Promise<void> {
  if (!path) return;

  const { error } = await supabase.storage.from(AVATAR_BUCKET).remove([path]);

  if (error) {
    // Logged, never surfaced. The slot is already correct; what is left is an
    // orphaned file, which costs storage and nothing else. Telling somebody
    // their photo failed to save when it saved would be worse than the orphan.
    logServerError("avatars:remove", error);
  }
}

export async function saveSlot(
  slot: number,
  photoId: string,
): Promise<PhotoActionResult> {
  if (!isPhotoSlot(slot)) {
    return { ok: false, error: "That is not one of your photo slots." };
  }

  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_photo_slot", {
    p_position: slot,
    p_photo_id: photoId,
  });

  if (error) {
    logServerError("photos:set_photo_slot", error);
    return { ok: false, error: photoErrorMessage(error.code) };
  }

  // The displaced photo, if the slot was occupied. Null otherwise.
  await deleteObject(supabase, typeof data === "string" ? data : null);

  revalidatePath("/profile");
  return { ok: true };
}

export async function removeSlot(slot: number): Promise<PhotoActionResult> {
  if (!isPhotoSlot(slot)) {
    return { ok: false, error: "That is not one of your photo slots." };
  }

  const supabase = await createClient();

  const { data, error } = await supabase.rpc("clear_photo_slot", {
    p_position: slot,
  });

  if (error) {
    logServerError("photos:clear_photo_slot", error);
    return { ok: false, error: photoErrorMessage(error.code) };
  }

  // Null when the slot was already empty, which the function treats as a
  // non-event rather than a refusal — a double tap should not produce a
  // failure page.
  await deleteObject(supabase, typeof data === "string" ? data : null);

  revalidatePath("/profile");
  return { ok: true };
}

export async function setSlotVisibility(
  slot: number,
  visibility: SlotVisibility,
): Promise<PhotoActionResult> {
  if (!isPhotoSlot(slot)) {
    return { ok: false, error: "That is not one of your photo slots." };
  }

  // Checked here as well as in the function and the constraint. The control
  // sends a value it computed from a cycle, so a bad one means the page is
  // stale rather than that somebody is poking at it — but it is still a value
  // arriving from a browser.
  if (!isSlotVisibility(visibility)) {
    return { ok: false, error: "That is not one of the visibility settings." };
  }

  const supabase = await createClient();

  const { error } = await supabase.rpc("set_photo_visibility", {
    p_position: slot,
    p_visibility: visibility,
  });

  if (error) {
    logServerError("photos:set_photo_visibility", error);
    return { ok: false, error: photoErrorMessage(error.code) };
  }

  revalidatePath("/profile");
  return { ok: true };
}
