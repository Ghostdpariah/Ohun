"use client";

import { useState } from "react";
import { Music, Trash2 } from "lucide-react";
import { removeTrack } from "@/app/(shell)/upload/actions";

type YourTrackRowProps = {
  id: string;
  title: string;
  genre: string;
  plays: number;
  saves: number;
};

/**
 * One published track, with its counts and a two-step remove.
 *
 * The counts come from my_track_stats() (0012): aggregates over the caller's
 * own tracks, never the identity of anyone who listened or saved.
 *
 * The first tap only opens the confirmation — the server action is not
 * reachable until the second tap confirms. Removal is irreversible from the
 * app (the row becomes 'removed' and the track leaves the feed), so it does
 * not belong behind a single tap next to a scroll gesture.
 *
 * The form itself is only mounted while confirming, which also means there is
 * no hidden submit button to fire by pressing Enter in another field.
 */
export function YourTrackRow({
  id,
  title,
  genre,
  plays,
  saves,
}: YourTrackRowProps) {
  const [confirming, setConfirming] = useState(false);

  return (
    <li className="overflow-hidden rounded-[14px] bg-surface-1">
      <div className="flex h-[68px] items-center gap-3 px-3">
        <div className="flex size-[44px] shrink-0 items-center justify-center rounded-[8px] bg-surface-2">
          <Music aria-hidden="true" size={18} className="text-muted" />
        </div>

        <div className="min-w-0 flex-1">
          <p className="truncate text-[15px] font-bold">{title}</p>
          <p className="truncate text-[13px] text-muted">
            {genre} · {plays} {plays === 1 ? "play" : "plays"} · {saves}{" "}
            {saves === 1 ? "save" : "saves"}
          </p>
        </div>

        {confirming ? null : (
          <button
            type="button"
            onClick={() => setConfirming(true)}
            aria-label={`Remove ${title}`}
            className="flex size-11 items-center justify-center rounded-full text-danger transition-colors hover:bg-surface-2"
          >
            <Trash2 aria-hidden="true" size={20} strokeWidth={2} />
          </button>
        )}
      </div>

      {confirming ? (
        <div className="border-t border-border px-3 py-3">
          <p
            role="alert"
            className="text-[13px] font-bold leading-[1.45] text-text"
          >
            Remove {title}? Students won&rsquo;t be able to play it.
          </p>

          <form action={removeTrack} className="mt-3 flex gap-2">
            <input type="hidden" name="track_id" value={id} />
            <button
              type="button"
              onClick={() => setConfirming(false)}
              className="h-[var(--h-button)] flex-1 rounded-button bg-surface-2 text-sm font-bold text-text transition-colors hover:bg-surface-3"
            >
              Cancel
            </button>
            <button
              type="submit"
              className="h-[var(--h-button)] flex-1 rounded-button bg-danger text-sm font-extrabold text-white"
            >
              Remove
            </button>
          </form>
        </div>
      ) : null}
    </li>
  );
}
