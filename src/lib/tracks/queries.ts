import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import type { TrackGenre } from "@/lib/tracks/constants";
import type { DbError } from "@/lib/profile/queries";

export type FeedTrack = {
  id: string;
  artist_id: string;
  title: string;
  genre: string;
  artist_name: string;
  cover_path: string | null;
  cover_thumb_path: string | null;
  size_bytes: number;
  created_at: string;
};

export type FeedResult =
  | { status: "ok"; hero: FeedTrack | null; tracks: FeedTrack[] }
  | { status: "error"; table: string; error: DbError };

export type UploadPageTrack = {
  id: string;
  title: string;
  genre: string;
  status: string;
  created_at: string;
  cover_thumb_path: string | null;
  /** From my_track_stats() — counts only, never identities. */
  plays: number;
  saves: number;
};

/**
 * A note on the cap: 100 is a page size, not a product limit. The feed shows
 * the newest 100 published tracks and nothing older; a "See all" screen with
 * paging lands with the chart in M4. Without a cap the query would return the
 * whole campus's catalogue into one render.
 */

export type UploadPageData = {
  userId: string;
  isArtist: boolean;
  artistName: string | null;
  tracks: UploadPageTrack[];
  /** From my_follower_count() — a count, never a list. */
  followerCount: number;
};

export type UploadPageResult =
  | { status: "ok"; data: UploadPageData }
  | { status: "error"; table: string; error: DbError };

/**
 * The track row the playback route handler reads. audio_path is included
 * here and ONLY here — this type never crosses into a client component.
 */
export type TrackForPlayback = {
  id: string;
  audio_path: string;
  status: string;
};

function toDbError(error: {
  code?: string | null;
  message?: string;
}): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

/**
 * Fetches published tracks newest-first, with the artist name joined from
 * the artists table, optionally narrowed to one genre.
 *
 * `hero` is the newest published track — of the filtered set, when a genre is
 * chosen. It is also the first element of `tracks`: the hero card spotlights
 * that track rather than replacing it, so the newest upload is still reachable
 * by scrolling the list like any other.
 *
 * The filter runs in SQL rather than over the fetched page. Filtering in
 * JavaScript would mean "the newest 100 tracks overall, then narrow", which
 * silently loses an older track whose genre has nothing newer — the chips
 * would claim a genre is empty when it is not.
 *
 * RLS: tracks_select_published lets members see published tracks, and
 * artists_select_members lets them see all artist rows. The join is safe
 * because both policies gate on is_member().
 *
 * audio_path is deliberately not selected. The feed never needs it.
 */
export async function getFeedData(
  genre?: TrackGenre | null,
): Promise<FeedResult> {
  const supabase = await createClient();

  const base = supabase
    .from("tracks")
    .select(
      `${selectList("tracks")},artists:artist_id(artist_name)`,
    )
    .eq("status", "published");

  const filtered = genre ? base.eq("genre", genre) : base;

  const { data, error } = await filtered
    .order("created_at", { ascending: false })
    .limit(100);

  if (error) {
    logServerError("tracks:feed", error);
    return {
      status: "error",
      table: "tracks",
      error: toDbError(error),
    };
  }

  const rows = (data ?? []) as unknown as Array<{
    id: string;
    artist_id: string;
    title: string;
    genre: string;
    cover_path: string | null;
    cover_thumb_path: string | null;
    size_bytes: number;
    status: string;
    created_at: string;
    artists: { artist_name: string } | null;
  }>;

  const tracks: FeedTrack[] = rows.map((row) => ({
    id: row.id,
    artist_id: row.artist_id,
    title: row.title,
    genre: row.genre,
    artist_name: row.artists?.artist_name ?? "Unknown artist",
    cover_path: row.cover_path,
    cover_thumb_path: row.cover_thumb_path,
    size_bytes: row.size_bytes,
    created_at: row.created_at,
  }));

  return {
    status: "ok",
    hero: tracks[0] ?? null,
    // The whole published list, hero included. Nothing is removed here; the
    // feed decides how to present the first row.
    tracks,
  };
}

/**
 * Checks is_artist() and fetches the caller's own tracks (published + removed)
 * for the upload page's "Your tracks" list.
 *
 * is_artist() is an RPC call, not a column read — it returns a boolean about
 * the caller's own row, so nothing leaks.
 */
export async function getUploadPageData(): Promise<UploadPageResult> {
  const supabase = await createClient();

  const user = await getCurrentUser();

  if (!user) {
    return {
      status: "ok",
      data: {
        userId: "",
        isArtist: false,
        artistName: null,
        tracks: [],
        followerCount: 0,
      },
    };
  }

  // Five independent reads, asked together. They used to be asked one after the
  // other (is_artist, then the artist row, then the tracks, then the counts),
  // which made five round trips for a screen that needed one. A member who is NOT
  // an artist never looks at the rest: those answers are simply not read, and a
  // failure in them is only reported for somebody who is an artist, exactly as
  // before.
  //
  // is_artist() is the SECURITY DEFINER function; the artist name and the tracks
  // are ordinary reads (RLS lets an artist see their own removed tracks too:
  // tracks_select_published, status = 'published' or artist_id = auth.uid()); and
  // my_track_stats() and my_follower_count() are the only doors to track_plays and
  // artist_follows, which have no client grants.
  const [
    isArtistResult,
    artistResult,
    tracksResult,
    statsResult,
    followerResult,
  ] = await Promise.all([
    supabase.rpc("is_artist"),
    supabase
      .from("artists")
      .select(selectList("artists"))
      .eq("id", user.id)
      .maybeSingle(),
    supabase
      .from("tracks")
      .select(selectList("tracks"))
      .eq("artist_id", user.id)
      .order("created_at", { ascending: false }),
    supabase.rpc("my_track_stats"),
    supabase.rpc("my_follower_count"),
  ]);

  const { data: isArtistRaw, error: artistError } = isArtistResult;

  if (artistError) {
    logServerError("upload:is_artist", artistError);
    return {
      status: "error",
      table: "is_artist",
      error: toDbError(artistError),
    };
  }

  const isArtist = Boolean(isArtistRaw);

  if (!isArtist) {
    return {
      status: "ok",
      data: {
        userId: user.id,
        isArtist: false,
        artistName: null,
        tracks: [],
        followerCount: 0,
      },
    };
  }

  const { data: artistRow, error: artistReadError } = artistResult;

  if (artistReadError) {
    logServerError("upload:artists", artistReadError);
    return {
      status: "error",
      table: "artists",
      error: toDbError(artistReadError),
    };
  }

  const artistName =
    (artistRow as { artist_name?: string } | null)?.artist_name ?? null;

  const { data: trackRows, error: tracksError } = tracksResult;

  if (tracksError) {
    logServerError("upload:tracks", tracksError);
    return {
      status: "error",
      table: "tracks",
      error: toDbError(tracksError),
    };
  }

  const tracks: UploadPageTrack[] = (
    (trackRows ?? []) as unknown as Omit<UploadPageTrack, "plays" | "saves">[]
  ).map((row) => ({
    id: row.id,
    title: row.title,
    genre: row.genre,
    status: row.status,
    created_at: row.created_at,
    cover_thumb_path: row.cover_thumb_path,
    plays: 0,
    saves: 0,
  }));

  // A failure in the counts is not "zero". Rendering 0 plays over a broken
  // function would look like a quiet week rather than a schema fault, so it
  // surfaces like every other query failure on this page.
  if (statsResult.error) {
    logServerError("upload:my_track_stats", statsResult.error);
    return {
      status: "error",
      table: "my_track_stats",
      error: toDbError(statsResult.error),
    };
  }

  if (followerResult.error) {
    logServerError("upload:my_follower_count", followerResult.error);
    return {
      status: "error",
      table: "my_follower_count",
      error: toDbError(followerResult.error),
    };
  }

  // my_track_stats() returns a row per own track, zeros included, so a missing
  // entry would mean the two reads disagree — the default of 0 covers it
  // without pretending the count is real.
  const statsByTrack = new Map<
    string,
    { plays: number; saves: number }
  >();

  for (const row of (statsResult.data ?? []) as unknown as Array<{
    track_id: string;
    plays: number | string;
    saves: number | string;
  }>) {
    statsByTrack.set(row.track_id, {
      plays: Number(row.plays) || 0,
      saves: Number(row.saves) || 0,
    });
  }

  const withStats = tracks.map((track) => {
    const stats = statsByTrack.get(track.id);
    return {
      ...track,
      plays: stats?.plays ?? 0,
      saves: stats?.saves ?? 0,
    };
  });

  return {
    status: "ok",
    data: {
      userId: user.id,
      isArtist: true,
      artistName,
      tracks: withStats,
      followerCount: Number(followerResult.data) || 0,
    },
  };
}

/**
 * Fetches a single track for the playback route handler.
 *
 * This is the ONLY place audio_path is selected. The result type
 * (TrackForPlayback) is server-only and never imported by a client component.
 *
 * RLS: tracks_select_published lets a member read a published track, or their
 * own removed track. A removed track belonging to someone else is invisible,
 * so its signed URL is never minted — the feed stays clean.
 */
export async function getTrackForPlayback(
  trackId: string,
): Promise<
  | { status: "ok"; track: TrackForPlayback }
  | { status: "not-found" }
  | { status: "error"; error: DbError }
> {
  const supabase = await createClient();

  // Select audio_path explicitly here — it is not in selectList("tracks")
  // because the contract deliberately excludes it from client reads.
  const { data, error } = await supabase
    .from("tracks")
    .select("id,audio_path,status")
    .eq("id", trackId)
    .maybeSingle();

  if (error) {
    logServerError("playback:tracks", error);
    return { status: "error", error: toDbError(error) };
  }

  if (!data) return { status: "not-found" };

  const track = data as unknown as TrackForPlayback;

  // Only published tracks are playable. A removed track's row is visible to
  // its owner (RLS), but the audio should not play — the track is gone from
  // the feed, so the player should say "unavailable".
  if (track.status !== "published") return { status: "not-found" };

  return { status: "ok", track };
}
