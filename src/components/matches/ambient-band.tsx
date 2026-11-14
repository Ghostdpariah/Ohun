"use client";

import Link from "next/link";
import { Pause, Play } from "lucide-react";
import { usePlayer } from "@/components/player/player-provider";
import { logAmbientTap } from "@/lib/ambient/plays";

/**
 * The music band at the top of the matches screen.
 *
 * It renders only while the player's ambient mode is active, which is the
 * provider's decision: ambient takes over only when nothing was playing, so if
 * feed audio was playing when /matches opened there is no band and the
 * mini-player stays. This component never decides that.
 *
 * Four states, all drawn by the design (matches-*, match-expanded-*):
 *   playing    title, artist link, and a pause button
 *   paused     the same, with a play button, after the member pressed pause
 *   blocked    "Music is paused / Your phone needs one tap to start it", and a
 *              gold "Tap to play" — the browser refused play(), which is
 *              expected on a phone, not an error
 *   stalled    the queue could not be refilled or tracks kept failing, and the
 *              band SAYS so with a retry rather than falling silent
 */
export function AmbientBand() {
  const { ambient, current, playing, toggle } = usePlayer();

  if (!ambient.active) return null;

  const showTapToPlay = ambient.blocked;

  return (
    <section
      aria-label="Music while you match"
      className="flex h-[60px] items-center gap-2.5 rounded-2xl bg-surface-1 px-2"
    >
      <Cover url={current?.cover_url ?? null} />

      <div className="min-w-0 flex-1">
        {ambient.stalled ? (
          <>
            <div className="truncate text-sm font-extrabold">
              The music stopped
            </div>
            <div className="mt-0.5 truncate text-xs text-muted">
              We could not load more. Try again.
            </div>
          </>
        ) : showTapToPlay ? (
          <>
            <div className="truncate text-sm font-extrabold">
              Music is paused
            </div>
            <div className="mt-0.5 truncate text-xs text-muted">
              Your phone needs one tap to start it
            </div>
          </>
        ) : current ? (
          <>
            <div className="truncate text-sm font-extrabold">
              {current.title}
            </div>
            <div className="mt-0.5 flex items-center gap-1.5 text-xs text-muted">
              {playing ? <Bars /> : null}
              {/*
                The artist name is a link to the artist page, and following it
                must NOT stop the music. Before the navigation, handoff()
                switches the player out of ambient mode with the track playing
                where it is, as a feed play from that moment, with the
                mini-player back (see handoffAmbient in the provider). Then ONE
                tap is logged (log_ambient_tap: at most one per member, per
                track, per Lagos day). Both are synchronous or fire and forget,
                so the navigation never waits on either. The negative margins
                widen the hit area to the 44 px minimum without widening the
                text.
              */}
              <Link
                href={`/artists/${current.artist_id}`}
                onClick={() => {
                  ambient.handoff();
                  logAmbientTap(current.id);
                }}
                className="-my-3 truncate py-3 font-bold text-accent-text"
              >
                {current.artist_name}
              </Link>
              <span className="shrink-0">
                {playing ? "· playing while you match" : "· paused"}
              </span>
            </div>
          </>
        ) : (
          <div className="truncate text-sm font-extrabold">Loading music…</div>
        )}
      </div>

      {ambient.stalled || showTapToPlay ? (
        <button
          type="button"
          onClick={ambient.tapToPlay}
          aria-label={ambient.stalled ? "Try the music again" : "Play the music"}
          className="flex h-11 shrink-0 items-center gap-1.5 rounded-full bg-accent-fill px-4 text-sm font-extrabold text-on-accent"
        >
          <Play aria-hidden="true" size={16} fill="currentColor" />
          {ambient.stalled ? "Try again" : "Tap to play"}
        </button>
      ) : (
        <button
          type="button"
          onClick={toggle}
          disabled={!current}
          aria-label={playing ? "Pause the music" : "Play the music"}
          className="flex size-11 shrink-0 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3 disabled:opacity-50"
        >
          {playing ? (
            <Pause aria-hidden="true" size={18} fill="currentColor" />
          ) : (
            <Play aria-hidden="true" size={18} fill="currentColor" />
          )}
        </button>
      )}
    </section>
  );
}

function Cover({ url }: { url: string | null }) {
  // A cover is decoration, so it has no alt text and a missing one is just a
  // tile. The track's name and artist are the text.
  return url ? (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={url}
      alt=""
      width={40}
      height={40}
      className="size-10 shrink-0 rounded-[10px] bg-surface-2 object-cover"
    />
  ) : (
    <div
      aria-hidden="true"
      className="size-10 shrink-0 rounded-[10px] bg-surface-3"
    />
  );
}

function Bars() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 20 20"
      aria-hidden="true"
      className="shrink-0 text-accent-text"
    >
      <rect x="2" y="8" width="3" height="10" rx="1.5" fill="currentColor" />
      <rect x="8.5" y="3" width="3" height="15" rx="1.5" fill="currentColor" />
      <rect x="15" y="10" width="3" height="8" rx="1.5" fill="currentColor" />
    </svg>
  );
}
