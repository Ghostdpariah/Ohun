"use client";

import Link from "next/link";
import { Play } from "lucide-react";
import { MovementBadge } from "@/components/chart/movement-badge";
import { CoverArt } from "@/components/cover-art";
import { usePlayer } from "@/components/player/player-provider";
import { TrackReportButton } from "@/components/safety/track-report-button";
import type { ChartRowView } from "@/lib/chart/constants";

/**
 * One row of the chart, following design/screens/chart-*.html: the leader is the
 * gold card, everyone else is a 68 px row with the rank at the left and the
 * movement at the right.
 *
 * The row being played is marked by its tinted background and an accent title,
 * and keeps its movement badge.
 *
 * The rank is the one weekly_chart() returned. It is not counted here, so a row
 * that is missing does not close the numbers up.
 *
 * Playing goes through the provider, whose queue the page set to the chart in
 * chart order (QueueSource), so next and previous walk the chart. The ⋯ opens
 * "Report <track>" like every other place a track is listened to, and is not
 * drawn on your own track. The design has no ⋯ on these rows; it is the same
 * button the feed rows got, for the same reason.
 *
 * The leader card is a little taller than the design's, because the ⋯ needs a
 * 44 px target of its own and the play button already sits at the right.
 */
export function ChartRow({
  row,
  leader = false,
}: {
  row: ChartRowView;
  leader?: boolean;
}) {
  const { current, play } = usePlayer();
  const nowPlaying = current?.id === row.id;

  if (leader) {
    return (
      <div className="relative mb-2 mt-4 flex min-h-[128px] items-center gap-3 rounded-[20px] bg-accent-fill p-4 pr-[72px] text-on-accent">
        <span className="w-7 shrink-0 text-center text-[30px] font-extrabold">
          {row.rank}
        </span>

        <Cover row={row} size={64} />

        <div className="min-w-0 flex-1">
          <button
            type="button"
            onClick={() => play(row.id)}
            className="block max-w-full truncate text-left text-lg font-extrabold"
          >
            {row.title}
          </button>
          <Link
            href={`/artists/${row.artist_id}`}
            className="flex min-h-11 items-center truncate text-sm font-bold underline-offset-2 hover:underline"
          >
            {row.artist_name}
          </Link>
          <MovementBadge movement={row.movement} onGold />
        </div>

        <TrackReportButton
          trackId={row.id}
          title={row.title}
          artistId={row.artist_id}
          artistName={row.artist_name}
          onAccent
          className="absolute right-2 top-2"
        />

        <button
          type="button"
          aria-label={`Play ${row.title}`}
          onClick={() => play(row.id)}
          className="absolute bottom-4 right-4 flex size-12 items-center justify-center rounded-full bg-on-accent text-white"
        >
          <Play aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
        </button>
      </div>
    );
  }

  return (
    <div
      className={[
        "flex h-[68px] items-center gap-3 rounded-[14px] px-2",
        nowPlaying ? "bg-surface-1" : "",
      ].join(" ")}
    >
      <span className="w-6 shrink-0 text-center text-lg font-extrabold text-muted">
        {row.rank}
      </span>

      <button
        type="button"
        onClick={() => play(row.id)}
        aria-label={`Play ${row.title} by ${row.artist_name}`}
        className="shrink-0"
      >
        <Cover row={row} size={48} />
      </button>

      <div className="flex min-w-0 flex-1 flex-col justify-center">
        <button
          type="button"
          onClick={() => play(row.id)}
          className={[
            "block truncate text-left text-[15px] font-bold",
            nowPlaying ? "text-accent-text" : "text-text",
          ].join(" ")}
        >
          {row.title}
        </button>
        <Link
          href={`/artists/${row.artist_id}`}
          className="flex min-h-11 min-w-0 items-center"
        >
          <span className="truncate text-[13px] text-muted">
            {row.artist_name}
          </span>
        </Link>
      </div>

      {/* Always drawn, playing or not: the movement is the point of the row. */}
      <div className="flex w-11 shrink-0 justify-end">
        <MovementBadge movement={row.movement} />
      </div>

      <TrackReportButton
        trackId={row.id}
        title={row.title}
        artistId={row.artist_id}
        artistName={row.artist_name}
      />
    </div>
  );
}

function Cover({ row, size }: { row: ChartRowView; size: number }) {
  if (row.cover_url) {
    return (
      // eslint-disable-next-line @next/next/no-img-element -- public storage URL, sized by the thumbnail
      <img
        src={row.cover_url}
        alt=""
        width={size}
        height={size}
        loading="lazy"
        decoding="async"
        className="shrink-0 rounded-[10px] object-cover"
        style={{ width: size, height: size }}
      />
    );
  }

  return <CoverArt palette="blue" shape="circle" size={size} className="shrink-0" />;
}
