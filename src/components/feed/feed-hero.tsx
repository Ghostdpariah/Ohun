"use client";

import Link from "next/link";
import { Play } from "lucide-react";
import { usePlayer } from "@/components/player/player-provider";
import { TrackReportButton } from "@/components/safety/track-report-button";

type FeedHeroProps = {
  track: {
    id: string;
    artist_id: string;
    title: string;
    genre: string;
    artist_name: string;
    cover_url: string | null;
  };
};

/**
 * The gold hero card at the top of the feed, showing the newest published
 * track — or the newest in the selected genre.
 *
 * The cover is a plain <img> with width, height, loading="lazy" and
 * decoding="async" if a cover_url exists, otherwise the decorative SVG
 * from the placeholder design.
 *
 * Play goes through the provider, which owns the audio element. The ⋯ in the
 * corner opens "Report <track>" (TrackReportButton).
 */
export function FeedHero({ track }: FeedHeroProps) {
  const { play } = usePlayer();
  return (
    <section
      aria-labelledby="new-drop-title"
      className="relative mx-5 mt-3 h-[188px] overflow-hidden rounded-[24px] bg-accent-fill p-5 text-on-accent"
    >
      <svg
        width="190"
        height="190"
        viewBox="0 0 190 190"
        aria-hidden="true"
        className="pointer-events-none absolute -right-[30px] -top-[10px]"
      >
        <circle cx="110" cy="80" r="70" fill="var(--on-accent)" opacity="0.12" />
        <circle cx="130" cy="110" r="38" fill="var(--accent-soft)" />
        <rect
          x="40"
          y="120"
          width="60"
          height="60"
          rx="12"
          fill="var(--on-accent)"
          opacity="0.85"
        />
      </svg>

      <span className="relative inline-block rounded-full bg-on-accent px-2.5 py-1 text-xs font-extrabold text-white">
        New drop
      </span>

      {/* The ⋯ sits in the top-right corner, clear of the title block (right
          inset 90px) and the play button below it. The report sheet is
          portalled to the body, so the card's overflow-hidden cannot clip it.
          Not drawn on your own track. */}
      <TrackReportButton
        trackId={track.id}
        title={track.title}
        artistId={track.artist_id}
        artistName={track.artist_name}
        onAccent
        className="absolute right-2 top-2"
      />

      <div className="absolute bottom-5 left-5 right-[90px]">
        <h2
          id="new-drop-title"
          className="text-[26px] font-extrabold leading-[1.1] tracking-[-0.5px]"
        >
          {track.title}
        </h2>
        <p className="mt-1.5 text-sm font-bold">
          <Link
            href={`/artists/${track.artist_id}`}
            className="underline-offset-2 hover:underline"
          >
            {track.artist_name}
          </Link>
          <span className="font-bold"> · {track.genre}</span>
        </p>
      </div>

      <button
        type="button"
        aria-label={`Play ${track.title}`}
        onClick={() => play(track.id)}
        className="absolute bottom-5 right-5 flex size-14 items-center justify-center rounded-full bg-on-accent text-white"
      >
        <Play aria-hidden="true" size={24} fill="currentColor" strokeWidth={0} />
      </button>
    </section>
  );
}
