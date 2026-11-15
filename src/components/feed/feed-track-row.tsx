"use client";

import Link from "next/link";
import { AudioLines, Heart } from "lucide-react";
import { CoverArt } from "@/components/cover-art";
import { usePlayer } from "@/components/player/player-provider";
import { TrackReportButton } from "@/components/safety/track-report-button";

type FeedTrackRowProps = {
  track: {
    id: string;
    artist_id: string;
    title: string;
    genre: string;
    artist_name: string;
    cover_url: string | null;
  };
  /**
   * False on the artist's own page, where every row would link to the page you
   * are already on. The subtitle then shows the genre alone.
   */
  showArtist?: boolean;
};

/**
 * A track row.
 *
 * Three controls, side by side rather than nested: the cover and the title
 * play, the artist name navigates, the heart saves. A link cannot live inside a
 * button, so the row is a div holding siblings.
 *
 * The artist link is `min-h-11` — a 44 px tap target — because it sits directly
 * under a title that also plays. Without the height, a slightly low tap on the
 * name would start the track instead of opening the artist.
 *
 * The ⋯ after the heart opens "Report <track>" (TrackReportButton).
 *
 * The heart flips on the database response, not on the tap: the provider keeps
 * a per-track pending set, so this heart shows a pending state while its write
 * is in flight and every other row stays usable. Unsave is the same control.
 */
export function FeedTrackRow({ track, showArtist = true }: FeedTrackRowProps) {
  const { current, play, savedIds, pendingSaveIds, toggleSaved } = usePlayer();

  const nowPlaying = current?.id === track.id;
  const saved = savedIds.has(track.id);
  const saving = pendingSaveIds.has(track.id);

  return (
    <div
      className={[
        "flex h-[68px] w-full items-center gap-2 rounded-[14px] px-2",
        nowPlaying ? "bg-surface-1" : "",
      ].join(" ")}
    >
      <button
        type="button"
        onClick={() => play(track.id)}
        aria-label={`Play ${track.title} by ${track.artist_name}`}
        className="flex size-[52px] shrink-0 items-center justify-center"
      >
        {track.cover_url ? (
          <img
            src={track.cover_url}
            alt=""
            width={52}
            height={52}
            loading="lazy"
            decoding="async"
            className="size-[52px] rounded-[10px] object-cover"
          />
        ) : (
          <CoverArt palette="blue" shape="circle" size={52} />
        )}
      </button>

      <div className="flex min-w-0 flex-1 flex-col justify-center">
        <button
          type="button"
          onClick={() => play(track.id)}
          className={[
            "block truncate text-left text-[15px] font-bold",
            nowPlaying ? "text-accent-text" : "text-text",
          ].join(" ")}
        >
          {track.title}
        </button>

        {showArtist ? (
          <Link
            href={`/artists/${track.artist_id}`}
            className="flex min-h-11 min-w-0 items-center"
          >
            <span className="truncate text-[13px] text-muted">
              {track.artist_name} · {track.genre}
            </span>
          </Link>
        ) : (
          <span className="flex min-h-11 min-w-0 items-center">
            <span className="truncate text-[13px] text-muted">{track.genre}</span>
          </span>
        )}
      </div>

      {nowPlaying ? (
        <AudioLines
          aria-label="Now playing"
          role="img"
          size={22}
          className="shrink-0 text-accent-text"
        />
      ) : null}

      <button
        type="button"
        onClick={() => toggleSaved(track.id)}
        aria-pressed={saved}
        aria-label={saved ? `Unsave ${track.title}` : `Save ${track.title}`}
        disabled={saving}
        className="flex size-11 shrink-0 items-center justify-center rounded-full transition-opacity disabled:opacity-40"
      >
        <Heart
          aria-hidden="true"
          size={22}
          strokeWidth={2}
          className={saved ? "fill-saved text-saved" : "text-muted"}
        />
      </button>

      {/* The ⋯: report this track. Not drawn on your own. */}
      <TrackReportButton
        trackId={track.id}
        title={track.title}
        artistId={track.artist_id}
        artistName={track.artist_name}
      />
    </div>
  );
}
