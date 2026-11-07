"use client";

import { Play } from "lucide-react";
import { usePlayer } from "@/components/player/player-provider";
import type { PlayerTrack } from "@/components/player/queue";

type ArtistActionsProps = {
  tracks: PlayerTrack[];
  /** The artist's name, used as the "Playing from" label in the player. */
  label: string;
  artistId: string;
  /** Hidden on your own page — you cannot follow yourself. */
  isSelf: boolean;
};

/**
 * Play and Follow, side by side, per the artist profile design.
 *
 * Play sets the queue and starts the first track in the same handler. setQueue()
 * writes queueRef synchronously, so the play() that follows finds the track
 * immediately — the queue does not have to be in place from a previous render.
 *
 * Follow reuses the provider's per-artist state, the same one the Now Playing
 * screen uses, so the two cannot disagree about whether you follow someone.
 */
export function ArtistActions({
  tracks,
  label,
  artistId,
  isSelf,
}: ArtistActionsProps) {
  const { play, setQueue, followedIds, pendingFollowIds, toggleFollow } =
    usePlayer();

  const following = followedIds.has(artistId);
  const pending = pendingFollowIds.has(artistId);
  const empty = tracks.length === 0;

  return (
    <div className="mt-4 flex gap-2.5">
      <button
        type="button"
        disabled={empty}
        onClick={() => {
          if (empty) return;
          setQueue(tracks, label);
          play(tracks[0].id);
        }}
        className="flex h-12 flex-1 items-center justify-center gap-2 rounded-button bg-accent-fill text-[15px] font-extrabold text-on-accent transition-opacity disabled:opacity-50"
      >
        <Play aria-hidden="true" size={20} fill="currentColor" strokeWidth={0} />
        Play
      </button>

      {isSelf ? null : (
        <button
          type="button"
          aria-pressed={following}
          disabled={pending}
          onClick={() => toggleFollow(artistId)}
          className={[
            "h-12 flex-1 rounded-button text-[15px] font-extrabold transition-colors disabled:opacity-50",
            following
              ? "bg-surface-2 text-text"
              : "border-2 border-accent-text text-accent-text",
          ].join(" ")}
        >
          {following ? "Following" : "Follow"}
        </button>
      )}
    </div>
  );
}
