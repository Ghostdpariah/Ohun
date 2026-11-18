import type { Metadata } from "next";
import { CAMPUS_SHORT } from "@/lib/brand";
import { ChartEmpty } from "@/components/chart/chart-empty";
import { ChartRow } from "@/components/chart/chart-row";
import { DatabaseError } from "@/components/database-error";
import { QueueSource } from "@/components/player/queue-source";
import type { PlayerTrack } from "@/components/player/queue";
import {
  movementOf,
  weekRangeLabel,
  type ChartRowView,
} from "@/lib/chart/constants";
import { getChartData, type ChartEntry } from "@/lib/chart/queries";
import { coverPublicUrl } from "@/lib/tracks/storage";

/** "OAU Chart": the short campus name stays in everyday copy, read from the brand module. */
const CHART_TITLE = `${CAMPUS_SHORT} Chart`;

export const metadata: Metadata = {
  title: "Chart",
};

function toRowView(entry: ChartEntry): ChartRowView {
  const { track } = entry;

  return {
    rank: entry.rank,
    id: track.id,
    artist_id: track.artist_id,
    title: track.title,
    artist_name: track.artist_name,
    cover_url: coverPublicUrl(track.cover_thumb_path),
    movement: movementOf(entry.rank, entry.previousRank, entry.isNew),
  };
}

/** The queue entry, as the feed builds it: both cover sizes and the date. */
function toPlayerTrack(entry: ChartEntry): PlayerTrack {
  const { track } = entry;

  return {
    id: track.id,
    title: track.title,
    artist_name: track.artist_name,
    artist_id: track.artist_id,
    genre: track.genre,
    cover_url: coverPublicUrl(track.cover_thumb_path),
    cover_full_url: coverPublicUrl(track.cover_path),
    created_at: track.created_at,
  };
}

/**
 * /chart: the last completed Lagos week, Monday to Sunday, ranked by how many
 * different members played each track.
 *
 * Built from design/screens/chart-*.html WITHOUT the "This week / All time"
 * tabs: there is no All time (docs/DECISIONS.md, M6 CHART AND EVENTS, item 6),
 * and a single tab is not a tab. The chart is the same all week and changes on
 * Monday; that is what "shown from Monday" means.
 *
 * Three states besides the chart itself, and they are different sentences:
 *   * the database failed: DatabaseError, with the function named in
 *     development;
 *   * chart_week().ready is false: "The first chart drops Monday";
 *   * ready, but weekly_chart() returned nothing the member may see:
 *     "No chart this week".
 *
 * The page reads no counts and no person: weekly_chart() returns neither, and
 * the queue the player walks is the chart in chart order.
 */
export default async function ChartPage() {
  const result = await getChartData();

  if (result.status === "error") {
    return <DatabaseError table={result.table} error={result.error} />;
  }

  const { week, ready, entries } = result.data;
  const range = ready ? weekRangeLabel(week.start, week.end) : null;

  const rows = entries.map(toRowView);
  const [leader, ...rest] = rows;

  return (
    <div className="px-5 pb-6">
      <header className="pt-3">
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          {CHART_TITLE}
        </h1>
        <p className="mt-0.5 text-[13px] text-muted">
          {range ? `Top tracks on campus, ${range}` : "Top tracks on campus"}
        </p>
      </header>

      {!ready ? (
        <ChartEmpty title="The first chart drops Monday">
          It ranks what the campus played over a whole week, and the first full
          week has not finished yet.
        </ChartEmpty>
      ) : leader === undefined ? (
        <ChartEmpty title="No chart this week">
          Not enough was played last week to make a chart. Play something and
          it could be here next Monday.
        </ChartEmpty>
      ) : (
        <>
          <QueueSource tracks={entries.map(toPlayerTrack)} label={CHART_TITLE} />

          <ChartRow row={leader} leader />

          <ul>
            {rest.map((row) => (
              <li key={row.id}>
                <ChartRow row={row} />
              </li>
            ))}
          </ul>

          <p className="mt-4 px-2 text-xs leading-[1.5] text-muted">
            Ranked by how many different members played each track, not counting
            its own artist. It changes every Monday.
          </p>
        </>
      )}
    </div>
  );
}
