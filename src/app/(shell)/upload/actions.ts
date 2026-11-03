"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { logDevError } from "@/lib/log";
import { codeForRemoveError, type UploadErrorCode } from "@/lib/tracks/errors";

/**
 * Removes a track by calling remove_my_track() — the only way status changes
 * from a client.
 *
 * The function takes the track id and checks ownership internally
 * (WHERE artist_id = auth.uid()), so the server action does not need to
 * verify ownership separately. If the track is not the caller's, the function
 * raises track_not_found and nothing changes.
 *
 * Failures travel back as a fixed code, never as a message: the page owns the
 * wording, so a hand-made /upload?error=... link cannot render text of its own.
 */

function failWithError(code: UploadErrorCode): never {
  redirect(`/upload?error=${code}`);
}

export async function removeTrack(formData: FormData): Promise<void> {
  const trackId = formData.get("track_id");

  if (typeof trackId !== "string" || trackId.length === 0) {
    failWithError("bad_request");
  }

  const supabase = await createClient();

  const { error } = await supabase.rpc("remove_my_track", {
    p_track_id: trackId,
  });

  if (error) {
    logDevError("removeTrack", error);
    failWithError(codeForRemoveError(error));
  }

  revalidatePath("/upload");
  revalidatePath("/feed");
  redirect("/upload");
}
