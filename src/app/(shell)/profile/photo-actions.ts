"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import { AVATAR_BUCKET } from "@/lib/profile/photo";

/**
 * Server actions for the profile photo.
 *
 * The browser uploads the bytes straight to storage; these actions are the only
 * thing that touches profiles.photo_path, and they are where the ordering
 * lives:
 *
 *   replace  upload -> set_my_photo -> delete the old object
 *   remove   clear_my_photo -> delete the object
 *
 * The order is the point. Deleting first would leave the profile pointing at a
 * file that is gone if the database call then failed.
 */

export type PhotoActionResult = { ok: true } | { ok: false; error: string };

function messageForPhotoError(code: string | null | undefined): string {
  switch (code) {
    case "P0013":
      return "That photo was not stored in your folder. Try uploading it again.";
    case "P0014":
      return "The upload did not finish. Try again.";
    case "P0015":
      return "That photo is too large. Try a smaller one.";
    case "P0016":
      return "That file is not a WebP. Use Chrome if this keeps happening.";
    default:
      return "We could not save that photo. Try again.";
  }
}

/** The caller's current path, read before it is replaced. */
async function readCurrentPath(
  supabase: Awaited<ReturnType<typeof createClient>>,
  userId: string,
): Promise<{ ok: true; path: string | null } | { ok: false }> {
  const { data, error } = await supabase
    .from("profiles")
    .select(selectList("profiles"))
    .eq("id", userId)
    .maybeSingle();

  if (error) {
    logServerError("profiles:photo_path", error);
    return { ok: false };
  }

  return {
    ok: true,
    path: (data as { photo_path: string | null } | null)?.photo_path ?? null,
  };
}

export async function setMyPhoto(path: string): Promise<PhotoActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { ok: false, error: "You are signed out. Sign in and try again." };
  }

  // A cheap refusal before the database sees anything. set_my_photo() checks
  // the same thing properly; this only avoids the round trip.
  if (!path.startsWith(`${user.id}/`)) {
    return { ok: false, error: "That photo is not yours to set." };
  }

  const current = await readCurrentPath(supabase, user.id);
  if (!current.ok) {
    return { ok: false, error: "We could not read your profile. Try again." };
  }

  const { error } = await supabase.rpc("set_my_photo", { p_path: path });

  if (error) {
    logServerError("set_my_photo", error);

    // The object is uploaded but now unreferenced. Remove it here rather than
    // leaving it to the browser: a closed tab would orphan the file.
    const { error: cleanupError } = await supabase.storage
      .from(AVATAR_BUCKET)
      .remove([path]);
    if (cleanupError) logServerError("avatars:cleanup_failed_upload", cleanupError);

    return { ok: false, error: messageForPhotoError(error.code) };
  }

  // Only now is the previous object safe to delete.
  if (current.path && current.path !== path) {
    const { error: removeError } = await supabase.storage
      .from(AVATAR_BUCKET)
      .remove([current.path]);
    if (removeError) logServerError("avatars:remove_previous", removeError);
  }

  revalidatePath("/profile");
  return { ok: true };
}

export async function clearMyPhoto(): Promise<PhotoActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { ok: false, error: "You are signed out. Sign in and try again." };
  }

  const current = await readCurrentPath(supabase, user.id);
  if (!current.ok) {
    return { ok: false, error: "We could not read your profile. Try again." };
  }

  const { error } = await supabase.rpc("clear_my_photo");

  if (error) {
    logServerError("clear_my_photo", error);
    return { ok: false, error: "We could not remove that photo. Try again." };
  }

  // The row is already clear, so a failed delete leaves an unreferenced object
  // rather than a broken profile. Worth logging, not worth failing the action.
  if (current.path) {
    const { error: removeError } = await supabase.storage
      .from(AVATAR_BUCKET)
      .remove([current.path]);
    if (removeError) logServerError("avatars:remove_cleared", removeError);
  }

  revalidatePath("/profile");
  return { ok: true };
}
