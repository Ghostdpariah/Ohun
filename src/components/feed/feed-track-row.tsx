"use client";

import { AudioLines, Heart } from "lucide-react";
import { CoverArt } from "@/components/cover-art";
import { usePlayer } from "@/components/player/player-provider";

type FeedTrackRowProps = {
  track: {
    id: string;
    title: string;
    genre: string;
    artist_name: string;
    cover_url: string | null;
  };
};

/**
 * A track row in the feed list.
 *
 * Two controls, side by side rather than nested: the body plays the track, the
 * heart saves it. A button inside a button is invalid HTML, so the row is a
 * div holding two sibling buttons.
 *
 * The heart flips on the database response, not on the tap — the provider keeps
 * a per-track pending set, so this one heart shows a pending state while its
 * write is in flight and every other row stays usable. Unsave is the same
 * control: it reads the current state and sends the opposite write.
 *
 * A failed write leaves the heart where it was and puts a line above the list.
 */
export function FeedTrackRow({ track }: FeedTrackRowProps) {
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
        className="flex min-w-0 flex-1 items-center gap-3 text-left"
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

        <span className="min-w-0 flex-1">
          <span
            className={[
              "block truncate text-[15px] font-bold",
              nowPlaying ? "text-accent-text" : "text-text",
            ].join(" ")}
          >
            {track.title}
          </span>
          <span className="mt-0.5 block truncate text-[13px] text-muted">
            {track.artist_name} · {track.genre}
          </span>
        </span>

        {nowPlaying ? (
          <AudioLines
            aria-label="Now playing"
            role="img"
            size={22}
            className="shrink-0 text-accent-text"
          />
        ) : null}
      </button>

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
    </div>
  );
}
