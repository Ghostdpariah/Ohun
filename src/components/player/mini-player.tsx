"use client";

import Link from "next/link";
import { AudioLines, Pause, Play } from "lucide-react";
import { usePlayer } from "@/components/player/player-provider";

/**
 * The docked mini-player, sitting above the nav.
 *
 * Tapping the bar opens Now Playing; tapping the round button toggles
 * playback without navigating. They are siblings, not nested, because a button
 * inside a link is invalid HTML and the browser will move it.
 *
 * Renders nothing when no track has been chosen — an empty bar with a play
 * button would be a control that does nothing.
 */
export function MiniPlayer() {
  const { current, playing, position, duration, unavailable, toggle } =
    usePlayer();

  if (!current) return null;

  const progress =
    duration > 0 ? Math.min(100, Math.round((position / duration) * 100)) : 0;

  return (
    <div className="relative mx-3 mb-2 flex h-[60px] shrink-0 items-center gap-3 overflow-hidden rounded-[16px] bg-surface-3 px-2">
      <Link
        href="/now-playing"
        aria-label={`Open player: ${current.title} by ${current.artist_name}`}
        className="flex min-w-0 flex-1 items-center gap-3"
      >
        {current.cover_url ? (
          <img
            src={current.cover_url}
            alt=""
            width={44}
            height={44}
            loading="lazy"
            decoding="async"
            className="size-11 shrink-0 rounded-[8px] object-cover"
          />
        ) : (
          <span className="flex size-11 shrink-0 items-center justify-center rounded-[8px] bg-surface-2">
            <AudioLines aria-hidden="true" size={20} className="text-muted" />
          </span>
        )}

        <span className="min-w-0 flex-1">
          <span className="block truncate text-sm font-bold">
            {current.title}
          </span>
          <span className="block truncate text-xs text-muted">
            {unavailable ? "Audio unavailable" : current.artist_name}
          </span>
        </span>
      </Link>

      <button
        type="button"
        aria-label={playing ? "Pause" : "Play"}
        onClick={toggle}
        disabled={unavailable}
        className="flex size-11 shrink-0 items-center justify-center rounded-full bg-accent-fill text-on-accent disabled:opacity-50"
      >
        {playing ? (
          <Pause aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
        ) : (
          <Play aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
        )}
      </button>

      <div
        aria-hidden="true"
        className="absolute bottom-0 left-0 h-[3px] bg-accent-fill transition-[width] duration-200"
        style={{ width: `${progress}%` }}
      />
    </div>
  );
}
