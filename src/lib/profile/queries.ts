import "server-only";

import { createClient } from "@/lib/supabase/server";
import type { PhotoVisibility } from "@/lib/profile/constants";

export type ProfileRow = {
  id: string;
  display_name: string;
  /** False until the person picks a name. While false, never render the name. */
  display_name_set: boolean;
  photo_url: string | null;
  genres: string[];
  intents: string[];
  photo_visibility: PhotoVisibility;
  created_at: string;
};

export type PinnedSong = {
  id: string;
  position: number;
  title: string;
  artist: string;
};

export type ProfilePageData = {
  userId: string;
  profile: ProfileRow;
  songs: PinnedSong[];
};

/**
 * One auth call, two parallel reads. RLS limits both to the caller's own rows,
 * so no user_id filter is strictly needed — it is included to keep the intent
 * obvious and the query indexable.
 */
export async function getProfilePageData(): Promise<ProfilePageData | null> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return null;

  const [profileResult, songsResult] = await Promise.all([
    supabase
      .from("profiles")
      .select(
        "id, display_name, display_name_set, photo_url, genres, intents, photo_visibility, created_at",
      )
      .eq("id", user.id)
      .maybeSingle(),
    supabase
      .from("pinned_songs")
      .select("id, position, title, artist")
      .eq("user_id", user.id)
      .order("position", { ascending: true }),
  ]);

  const profile = profileResult.data as ProfileRow | null;
  if (!profile) return null;

  return {
    userId: user.id,
    profile,
    songs: (songsResult.data ?? []) as PinnedSong[],
  };
}

/** Settings only needs the current value for its row. */
export async function getPhotoVisibility(): Promise<PhotoVisibility> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return "matches";

  const { data } = await supabase
    .from("profiles")
    .select("photo_visibility")
    .eq("id", user.id)
    .maybeSingle();

  const value = (data as { photo_visibility?: string } | null)?.photo_visibility;

  return value === "everyone" ? "everyone" : "matches";
}
