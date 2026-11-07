"use client";

import { useEffect } from "react";
import { usePlayer } from "@/components/player/player-provider";
import type { PlayerTrack } from "@/components/player/queue";

/**
 * Hands a list to the player as the queue.
 *
 * Renders nothing. It exists so a server component can stay a server component:
 * the queue is server data, but only a client component can push it into the
 * provider.
 *
 * setQueue() compares id signatures and ignores an identical list, so a
 * re-render does not churn player state. The label is compared separately:
 * changing filter renames the source without necessarily changing the queue.
 *
 * Used by the feed and by the artist page — anywhere the screen owns a list the
 * player should walk.
 */
export function QueueSource({
  tracks,
  label,
}: {
  tracks: PlayerTrack[];
  /** What the queue is: "Fresh from campus", a genre, or an artist's name. */
  label: string;
}) {
  const { setQueue } = usePlayer();

  useEffect(() => {
    setQueue(tracks, label);
  }, [tracks, label, setQueue]);

  return null;
}
