import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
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

export type DbError = { code: string; message: string };

/**
 * "Found nothing" and "the query failed" are different outcomes and are never
 * collapsed into one. A missing row means no profile; a failed query means the
 * database is not what the code thinks it is, which must surface.
 */
export type ProfilePageResult =
  | { status: "ok"; data: ProfilePageData }
  | { status: "no-profile" }
  | { status: "error"; table: string; error: DbError };

export type PhotoVisibilityResult =
  | { status: "ok"; value: PhotoVisibility }
  | { status: "error"; table: string; error: DbError };

function toDbError(error: {
  code?: string | null;
  message?: string;
}): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

/** Logs in every environment, then returns the shape the caller renders. */
function logAndWrap(
  table: string,
  error: { code?: string | null; message?: string },
): DbError {
  logServerError(`${table}:select`, error);
  return toDbError(error);
}

/**
 * One auth call, two parallel reads. RLS limits both to the caller's own rows,
 * so no user_id filter is strictly needed — it is included to keep the intent
 * obvious and the query indexable.
 */
export async function getProfilePageData(): Promise<ProfilePageResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { status: "no-profile" };

  const [profileResult, songsResult] = await Promise.all([
    supabase
      .from("profiles")
      .select(selectList("profiles"))
      .eq("id", user.id)
      .maybeSingle(),
    supabase
      .from("pinned_songs")
      .select(selectList("pinned_songs"))
      .eq("user_id", user.id)
      .order("position", { ascending: true }),
  ]);

  if (profileResult.error) {
    return {
      status: "error",
      table: "profiles",
      error: logAndWrap("profiles", profileResult.error),
    };
  }

  if (songsResult.error) {
    return {
      status: "error",
      table: "pinned_songs",
      error: logAndWrap("pinned_songs", songsResult.error),
    };
  }

  const profile = profileResult.data as ProfileRow | null;
  if (!profile) return { status: "no-profile" };

  return {
    status: "ok",
    data: {
      userId: user.id,
      profile,
      // selectList() is a runtime string, so the typed client cannot infer the
      // row shape. The contract file is what guarantees the columns exist.
      songs: (songsResult.data ?? []) as unknown as PinnedSong[],
    },
  };
}

/** Settings only needs the current value for its row. */
export async function getPhotoVisibility(): Promise<PhotoVisibilityResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { status: "ok", value: "matches" };

  const { data, error } = await supabase
    .from("profiles")
    .select(selectList("profiles"))
    .eq("id", user.id)
    .maybeSingle();

  if (error) {
    return {
      status: "error",
      table: "profiles",
      error: logAndWrap("profiles", error),
    };
  }

  const value = (data as { photo_visibility?: string } | null)?.photo_visibility;

  return { status: "ok", value: value === "everyone" ? "everyone" : "matches" };
}
