"use client";

import { useEffect } from "react";
import { usePlayer } from "@/components/player/player-provider";
import type { PlayerTrack } from "@/components/player/queue";

/**
 * Hands the feed's list to the player as the queue.
 *
 * Renders nothing. It exists so the feed page can stay a server component:
 * the queue is server data, but only a client component can push it into the
 * provider.
 *
 * setQueue() compares id signatures and ignores an identical list, so a
 * re-render does not churn player state. The label is compared separately:
 * changing filter renames the source without necessarily changing the queue.
 */
export function FeedQueue({
  tracks,
  label,
}: {
  tracks: PlayerTrack[];
  /** What the queue is: "Fresh from campus", or that plus the genre filter. */
  label: string;
}) {
  const { setQueue } = usePlayer();

  useEffect(() => {
    setQueue(tracks, label);
  }, [tracks, label, setQueue]);

  return null;
}
