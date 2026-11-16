import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import type { DbError } from "@/lib/profile/queries";
import type { FeedTrack } from "@/lib/tracks/queries";

/**
 * The chart screen's data (0031).
 *
 * Three reads in two steps, and the order of the steps is the point:
 *
 *   1. chart_week() says which week the chart is and whether a chart EXISTS yet
 *      ("ready" is false until a deliberate play was logged before the current
 *      week began, which is the screen's "The first chart drops Monday"), and
 *      weekly_chart() returns the ranking: rank, track id, the rank the week
 *      before, and whether the track is new. No counts, no person. They do not
 *      depend on each other, so they run together.
 *   2. The tracks themselves, read through the ordinary tracks read, which is
 *      where the viewer's own hiding already lives (RLS: published only, and a
 *      blocked or suspended artist's tracks are not returned).
 *
 * The chart is already ranked among what THIS viewer may see (0031: hiding runs
 * before ranking, so there are no gaps to give anybody away). Step 3 is only
 * there to get titles and covers. A track the read does not return is dropped
 * and the numbers are NOT closed up: the two filters agree, so this can only
 * happen to a track that changed in the instant between the reads, and a
 * renumbered list would be wrong in a way nobody could see.
 *
 * audio_path is not selected; the player gets it from /api/play/[id].
 */

export type ChartEntry = {
  rank: number;
  previousRank: number | null;
  isNew: boolean;
  track: FeedTrack;
};

export type ChartData = {
  /** Monday and Sunday of the week the chart describes, as YYYY-MM-DD. */
  week: { start: string; end: string };
  ready: boolean;
  entries: ChartEntry[];
};

export type ChartResult =
  | { status: "ok"; data: ChartData }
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

type WeekRow = { week_start: string; week_end: string; ready: boolean };

type ChartRow = {
  rank: number;
  track_id: string;
  previous_rank: number | null;
  is_new: boolean;
};

type TrackRow = {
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
};

export async function getChartData(): Promise<ChartResult> {
  const supabase = await createClient();

  // Independent, so asked together: chart_week() says whether a chart exists yet
  // and weekly_chart() is the ranking. When there is no chart yet the ranking is
  // simply not used, which costs nothing and saves a whole round trip every other
  // time. The tracks below do depend on the ranking, and stay after it.
  const [weekResult, chartResult] = await Promise.all([
    supabase.rpc("chart_week"),
    supabase.rpc("weekly_chart"),
  ]);

  if (weekResult.error) {
    logServerError("chart:week", weekResult.error);
    return {
      status: "error",
      table: "chart_week",
      error: toDbError(weekResult.error),
    };
  }

  const weekRow = ((weekResult.data ?? []) as WeekRow[])[0];

  // The function always returns one row. No row means it was not the function
  // the code expects, which is a broken database and not an empty chart.
  if (!weekRow) {
    return {
      status: "error",
      table: "chart_week",
      error: { code: "unknown", message: "chart_week() returned no row" },
    };
  }

  const week = { start: weekRow.week_start, end: weekRow.week_end };

  if (!weekRow.ready) {
    return { status: "ok", data: { week, ready: false, entries: [] } };
  }

  if (chartResult.error) {
    logServerError("chart:weekly", chartResult.error);
    return {
      status: "error",
      table: "weekly_chart",
      error: toDbError(chartResult.error),
    };
  }

  const chartRows = (chartResult.data ?? []) as ChartRow[];

  if (chartRows.length === 0) {
    return { status: "ok", data: { week, ready: true, entries: [] } };
  }

  const { data, error } = await supabase
    .from("tracks")
    .select(`${selectList("tracks")},artists:artist_id(artist_name)`)
    .in(
      "id",
      chartRows.map((row) => row.track_id),
    )
    .eq("status", "published");

  if (error) {
    logServerError("chart:tracks", error);
    return { status: "error", table: "tracks", error: toDbError(error) };
  }

  const byId = new Map<string, FeedTrack>();

  for (const row of (data ?? []) as unknown as TrackRow[]) {
    byId.set(row.id, {
      id: row.id,
      artist_id: row.artist_id,
      title: row.title,
      genre: row.genre,
      artist_name: row.artists?.artist_name ?? "Unknown artist",
      cover_path: row.cover_path,
      cover_thumb_path: row.cover_thumb_path,
      size_bytes: row.size_bytes,
      created_at: row.created_at,
    });
  }

  const entries: ChartEntry[] = [];

  for (const row of chartRows) {
    const track = byId.get(row.track_id);
    if (!track) continue;

    entries.push({
      rank: row.rank,
      previousRank: row.previous_rank,
      isNew: row.is_new,
      track,
    });
  }

  entries.sort((a, b) => a.rank - b.rank);

  return { status: "ok", data: { week, ready: true, entries } };
}
