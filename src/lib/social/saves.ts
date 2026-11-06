"use client";

import { createClient } from "@/lib/supabase/client";
import { selectList } from "@/lib/schema-contract";
import { MAX_SAVES } from "@/lib/tracks/constants";

/**
 * Saved tracks, read and written straight from the browser.
 *
 * This is the one place the app writes a table directly instead of going
 * through a server action, and 0011 is built for exactly that: INSERT is
 * granted on `track_id` alone, user_id is filled by its auth.uid() default, and
 * the policy re-checks that the row belongs to the caller and that the track is
 * published. There is nothing a client can do here that it is not allowed to do.
 *
 * The reads are used to paint the hearts; the writes return whether the row
 * landed so the caller can flip the heart on confirmation rather than on hope.
 */

export type SavedIdsResult =
  | { ok: true; ids: string[] }
  | { ok: false; error: string };

export type WriteResult =
  | { ok: true }
  | { ok: false; error: string; limitReached?: boolean };

/** The caller's saved track ids. RLS scopes this to their own rows. */
export async function listSavedTrackIds(): Promise<SavedIdsResult> {
  const supabase = createClient();

  const { data, error } = await supabase
    .from("saved_tracks")
    .select(selectList("saved_tracks"));

  if (error) {
    return { ok: false, error: error.message };
  }

  const rows = (data ?? []) as unknown as { track_id: string }[];
  return { ok: true, ids: rows.map((row) => row.track_id) };
}

/**
 * Saves a track. Idempotent: a duplicate insert (23505) means the row is
 * already there, which is the state the caller wanted.
 */
export async function saveTrack(trackId: string): Promise<WriteResult> {
  const supabase = createClient();

  const { error } = await supabase
    .from("saved_tracks")
    .insert({ track_id: trackId });

  if (!error) return { ok: true };

  // Already saved — possibly by another tab.
  if (error.code === "23505") return { ok: true };

  // The limit trigger in 0011.
  if (error.code === "P0011" || error.message.includes("save_limit_reached")) {
    return {
      ok: false,
      error: `You can save up to ${MAX_SAVES} tracks. Remove one first.`,
      limitReached: true,
    };
  }

  return { ok: false, error: "We could not save that track. Try again." };
}

/**
 * Removes a save. The policy restricts the DELETE to the caller's own rows, so
 * matching on track_id alone cannot touch anyone else's row.
 */
export async function unsaveTrack(trackId: string): Promise<WriteResult> {
  const supabase = createClient();

  const { error } = await supabase
    .from("saved_tracks")
    .delete()
    .eq("track_id", trackId);

  if (!error) return { ok: true };

  return { ok: false, error: "We could not remove that save. Try again." };
}
