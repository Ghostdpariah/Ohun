"use client";

import { Play } from "lucide-react";
import { usePlayer } from "@/components/player/player-provider";
import {
  ShareIconButton,
  WhatsAppIconButton,
} from "@/components/share/share-controls";
import type { PlayerTrack } from "@/components/player/queue";

type ArtistActionsProps = {
  tracks: PlayerTrack[];
  /** The artist's name, used as the "Playing from" label in the player. */
  label: string;
  artistId: string;
  /** Hidden on your own page — you cannot follow yourself. */
  isSelf: boolean;
  /**
   * The artist's own invite link, already resolved to an absolute URL by the
   * page. Null when the caller is not a member or the artist's link is
   * switched off, and the control is then not rendered at all: a Share button
   * that cannot work should not be on the screen.
   */
  shareUrl: string | null;
  /**
   * The same link as a wa.me address with the message in it, for a device with
   * no share sheet. Null exactly when shareUrl is.
   */
  whatsAppUrl: string | null;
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
  shareUrl,
  whatsAppUrl,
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

      {/* Icon-only, and 48px square. Three labelled buttons in this row would
          each fall under the 44px minimum at 390px. */}
      {shareUrl ? <ShareIconButton url={shareUrl} title={label} /> : null}

      {/* Only where there is no share sheet (a laptop): a phone's sheet has
          WhatsApp in it, and a fourth button would not fit this row. */}
      {whatsAppUrl ? (
        <WhatsAppIconButton whatsAppUrl={whatsAppUrl} title={label} />
      ) : null}
    </div>
  );
}
