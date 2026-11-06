"use client";

import { createClient } from "@/lib/supabase/client";
import { selectList } from "@/lib/schema-contract";
import { MAX_FOLLOWS } from "@/lib/tracks/constants";

/**
 * Artist follows, read and written from the browser, same pattern as saves.
 *
 * 0011 grants INSERT on `artist_id` only, defaults user_id to auth.uid(), and
 * the policy re-checks ownership plus the user_id <> artist_id rule. Following
 * yourself is refused by both the check constraint and the policy.
 *
 * The artist learns a count, never a list: my_follower_count() (0012) is the
 * only thing that reads this table on the artist's behalf.
 */

export type FollowedIdsResult =
  | { ok: true; ids: string[] }
  | { ok: false; error: string };

export type FollowWriteResult =
  | { ok: true }
  | { ok: false; error: string; limitReached?: boolean };

export async function listFollowedArtistIds(): Promise<FollowedIdsResult> {
  const supabase = createClient();

  const { data, error } = await supabase
    .from("artist_follows")
    .select(selectList("artist_follows"));

  if (error) {
    return { ok: false, error: error.message };
  }

  const rows = (data ?? []) as unknown as { artist_id: string }[];
  return { ok: true, ids: rows.map((row) => row.artist_id) };
}

/** Idempotent, like saveTrack: an existing follow is the desired state. */
export async function followArtist(
  artistId: string,
): Promise<FollowWriteResult> {
  const supabase = createClient();

  const { error } = await supabase
    .from("artist_follows")
    .insert({ artist_id: artistId });

  if (!error) return { ok: true };

  if (error.code === "23505") return { ok: true };

  if (error.code === "P0012" || error.message.includes("follow_limit_reached")) {
    return {
      ok: false,
      error: `You can follow up to ${MAX_FOLLOWS} artists. Unfollow one first.`,
      limitReached: true,
    };
  }

  // 23514 is artist_follows_not_self — the only way to reach it is a bug in
  // the caller, since the UI never offers a follow button on your own track.
  if (error.code === "23514") {
    return { ok: false, error: "You cannot follow yourself." };
  }

  return { ok: false, error: "We could not follow that artist. Try again." };
}

export async function unfollowArtist(
  artistId: string,
): Promise<FollowWriteResult> {
  const supabase = createClient();

  const { error } = await supabase
    .from("artist_follows")
    .delete()
    .eq("artist_id", artistId);

  if (!error) return { ok: true };

  return { ok: false, error: "We could not unfollow that artist. Try again." };
}
