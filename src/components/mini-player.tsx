"use client";

import { useState } from "react";
import { Pause, Play } from "lucide-react";
import { CoverArt } from "@/components/cover-art";
import { NOW_PLAYING_ID, TRACKS } from "@/lib/mock-data";

/**
 * The docked mini-player slot. It is mounted in the shell layout so it
 * survives navigation. In M0 the transport only toggles its own icon and the
 * progress bar is a fixed placeholder — real audio arrives with the player in
 * M3, which will own this state.
 */
export function MiniPlayer() {
  const [playing, setPlaying] = useState(true);
  const track = TRACKS.find((item) => item.id === NOW_PLAYING_ID);

  if (!track) return null;

  return (
    <div className="relative mx-3 mb-2 flex h-[60px] shrink-0 items-center gap-3 overflow-hidden rounded-[16px] bg-surface-3 px-2">
      <CoverArt
        palette={track.cover.palette}
        shape={track.cover.shape}
        size={44}
        className="shrink-0"
      />

      <div className="min-w-0 flex-1">
        <p className="truncate text-sm font-bold">{track.title}</p>
        <p className="truncate text-xs text-muted">{track.artist}</p>
      </div>

      <button
        type="button"
        aria-label={playing ? "Pause" : "Play"}
        onClick={() => setPlaying((value) => !value)}
        className="flex size-11 shrink-0 items-center justify-center rounded-full bg-accent-fill text-on-accent"
      >
        {playing ? (
          <Pause aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
        ) : (
          <Play aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
        )}
      </button>

      <div
        aria-hidden="true"
        className="absolute bottom-0 left-0 h-[3px] w-[38%] bg-accent-fill"
      />
    </div>
  );
}
