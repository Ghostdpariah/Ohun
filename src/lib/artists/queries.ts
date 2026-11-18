import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import type { DbError } from "@/lib/profile/queries";

export type ArtistTrack = {
  id: string;
  artist_id: string;
  title: string;
  genre: string;
  cover_path: string | null;
  cover_thumb_path: string | null;
  size_bytes: number;
  created_at: string;
};

export type ArtistPageData = {
  artistId: string;
  artistName: string;
  /** A storage path, turned into a signed URL by the page. Never sent on. */
  photoPath: string | null;
  followerCount: number;
  tracks: ArtistTrack[];
  isSelf: boolean;
  isFollowing: boolean;
  /** 0037: has this artist passed the OAU email check. False when it cannot be read. */
  isVerified: boolean;
};

export type ArtistPageResult =
  | { status: "ok"; data: ArtistPageData }
  | { status: "not-found" }
  | { status: "error"; table: string; error: DbError };

function toDbError(error: { code?: string | null; message?: string }): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

function logAndWrap(
  table: string,
  error: { code?: string | null; message?: string },
): DbError {
  logServerError(`${table}:select`, error);
  return toDbError(error);
}

/** Cheap guard: a malformed id would otherwise reach PostgREST and raise 22P02. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Everything the artist page renders, in one round trip of parallel reads.
 *
 * Four of the five are gated by RLS or by a SECURITY DEFINER function:
 *
 *   artists            artists_select_members — any member may read the row
 *   tracks             tracks_select_published — published rows only
 *   artist_follower_count()  a count, never the followers
 *   artist_photo_path()      the path, only where can_view_photo() allows
 *   artist_follows     own rows only, which is exactly the "am I following"
 *                      question and nothing more
 */
export async function getArtistPageData(
  artistId: string,
): Promise<ArtistPageResult> {
  if (!UUID.test(artistId)) return { status: "not-found" };

  const supabase = await createClient();

  const user = await getCurrentUser();

  if (!user) return { status: "not-found" };

  const [
    artistResult,
    tracksResult,
    followersResult,
    photoResult,
    followResult,
    verifiedResult,
  ] = await Promise.all([
      supabase
        .from("artists")
        .select(selectList("artists"))
        .eq("id", artistId)
        .maybeSingle(),
      supabase
        .from("tracks")
        .select(selectList("tracks"))
        .eq("artist_id", artistId)
        .eq("status", "published")
        .order("created_at", { ascending: false }),
      supabase.rpc("artist_follower_count", { p_artist_id: artistId }),
      supabase.rpc("artist_photo_path", { p_artist_id: artistId }),
      supabase
        .from("artist_follows")
        .select(selectList("artist_follows"))
        .eq("artist_id", artistId),
      // 0037. A failed call, including a database without the migration, is "no badge":
      // it is decoration, never a reason to take the page down, so it is not an error here.
      supabase.rpc("artist_oau_verified", { p_artist_id: artistId }),
    ]);

  if (artistResult.error) {
    return {
      status: "error",
      table: "artists",
      error: logAndWrap("artists", artistResult.error),
    };
  }

  // No row is "no such artist", which is a 404 — not a database fault.
  if (!artistResult.data) return { status: "not-found" };

  if (tracksResult.error) {
    return {
      status: "error",
      table: "tracks",
      error: logAndWrap("tracks", tracksResult.error),
    };
  }

  if (followersResult.error) {
    return {
      status: "error",
      table: "artist_follower_count",
      error: logAndWrap("artist_follower_count", followersResult.error),
    };
  }

  if (photoResult.error) {
    return {
      status: "error",
      table: "artist_photo_path",
      error: logAndWrap("artist_photo_path", photoResult.error),
    };
  }

  if (followResult.error) {
    return {
      status: "error",
      table: "artist_follows",
      error: logAndWrap("artist_follows", followResult.error),
    };
  }

  const artist = artistResult.data as unknown as {
    id: string;
    artist_name: string;
  };

  return {
    status: "ok",
    data: {
      artistId: artist.id,
      artistName: artist.artist_name,
      photoPath: (photoResult.data as string | null) ?? null,
      followerCount: Number(followersResult.data) || 0,
      tracks: (tracksResult.data ?? []) as unknown as ArtistTrack[],
      isSelf: user.id === artist.id,
      isFollowing: (followResult.data ?? []).length > 0,
      isVerified: !verifiedResult.error && verifiedResult.data === true,
    },
  };
}
