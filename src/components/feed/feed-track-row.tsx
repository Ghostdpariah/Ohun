"use client";

import { AudioLines } from "lucide-react";
import { CoverArt } from "@/components/cover-art";

type FeedTrackRowProps = {
  track: {
    id: string;
    title: string;
    genre: string;
    artist_name: string;
    cover_url: string | null;
  };
  nowPlaying?: boolean;
};

/**
 * A track row in the feed list.
 *
 * The thumbnail is a plain <img> with width, height, loading="lazy" and
 * decoding="async" if cover_url exists, otherwise the CoverArt placeholder.
 *
 * No heart button — hearts are hidden until M3b. No dead controls.
 *
 * Tapping the row plays the track.
 */
export function FeedTrackRow({ track, nowPlaying = false }: FeedTrackRowProps) {
  return (
    <button
      type="button"
      onClick={() => {
        const event = new CustomEvent("play-track", { detail: track.id });
        window.dispatchEvent(event);
      }}
      className={[
        "flex h-[68px] w-full items-center gap-3 rounded-[14px] px-2 text-left",
        nowPlaying ? "bg-surface-1" : "",
      ].join(" ")}
      aria-label={`Play ${track.title} by ${track.artist_name}`}
    >
      {track.cover_url ? (
        <img
          src={track.cover_url}
          alt=""
          width={52}
          height={52}
          loading="lazy"
          decoding="async"
          className="size-[52px] shrink-0 rounded-[10px] object-cover"
        />
      ) : (
        <CoverArt
          palette="blue"
          shape="circle"
          size={52}
          className="shrink-0"
        />
      )}

      <div className="min-w-0 flex-1">
        <p
          className={[
            "truncate text-[15px] font-bold",
            nowPlaying ? "text-accent-text" : "text-text",
          ].join(" ")}
        >
          {track.title}
        </p>
        <p className="mt-0.5 truncate text-[13px] text-muted">
          {track.artist_name} · {track.genre}
        </p>
      </div>

      {nowPlaying ? (
        <AudioLines
          aria-label="Now playing"
          role="img"
          size={22}
          className="shrink-0 text-accent-text"
        />
      ) : null}
    </button>
  );
}
