"use client";

import Link from "next/link";
import {
  AudioLines,
  Heart,
  Pause,
  Play,
  SkipBack,
  SkipForward,
} from "lucide-react";
import { BackButton } from "@/components/back-button";
import { usePlayer } from "@/components/player/player-provider";
import { SeekBar } from "@/components/player/seek-bar";
import { isNewThisWeek } from "@/components/player/queue";
import { TrackReportButton } from "@/components/safety/track-report-button";

/**
 * Now Playing, following design/screens/now-playing-*.html.
 *
 * Share and Queue are deliberately absent: neither exists yet, and a button
 * that does nothing is worse than a screen with two controls fewer. Saved and
 * Follow are real, backed by 0011. The ⋯ at the top right opens "Report
 * <track>" (TrackReportButton); the design has nothing in that corner.
 *
 * Everything reads from the provider, so this screen is a view over playback
 * that is already happening — opening it never restarts the track.
 */
export function NowPlaying() {
  const {
    current,
    userId,
    sourceLabel,
    playing,
    position,
    duration,
    unavailable,
    savedIds,
    followedIds,
    pendingSaveIds,
    pendingFollowIds,
    saveError,
    followError,
    toggle,
    next,
    previous,
    seek,
    toggleSaved,
    toggleFollow,
  } = usePlayer();

  if (!current) {
    return (
      <div className="flex min-h-dvh flex-col items-center justify-center px-8 pb-[env(safe-area-inset-bottom)] pt-[env(safe-area-inset-top)] text-center">
        <AudioLines aria-hidden="true" size={40} className="text-muted" />
        <h1 className="mt-4 text-lg font-extrabold">Nothing playing</h1>
        <p className="mt-1 text-sm text-muted">
          Pick a track from the feed to start listening.
        </p>
        <Link
          href="/feed"
          className="mt-6 flex h-[var(--h-button)] items-center justify-center rounded-button bg-accent-fill px-6 text-sm font-extrabold text-on-accent"
        >
          Go to feed
        </Link>
      </div>
    );
  }

  const isSaved = savedIds.has(current.id);
  const isFollowing = followedIds.has(current.artist_id);
  const isOwnTrack = userId !== null && userId === current.artist_id;
  const savingThis = pendingSaveIds.has(current.id);
  const followingThis = pendingFollowIds.has(current.artist_id);

  return (
    <div className="mx-auto flex min-h-dvh w-full flex-col px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-[max(1rem,env(safe-area-inset-top))]">
      <header className="flex h-14 items-center justify-between">
        <BackButton label="Close player" direction="down" />

        {/* flex-1, not just min-w-0: the label then spans exactly the space
            between the close button and the spacer, so its text is centred on
            the column rather than on whatever width the string happens to be. */}
        <div className="min-w-0 flex-1 text-center">
          <p className="text-[12px] font-medium text-muted">Playing from</p>
          <p className="truncate text-sm font-bold">{sourceLabel}</p>
        </div>

        {/* The ⋯ takes the slot that used to be an empty spacer, and the box
            stays when the button is not drawn (your own track, or the member's
            id not known yet), so the label stays centred either way. */}
        <div className="size-11 shrink-0">
          <TrackReportButton
            trackId={current.id}
            title={current.title}
            artistId={current.artist_id}
            artistName={current.artist_name}
            className=""
          />
        </div>
      </header>

      {/* Cover, or the placeholder when the artist did not upload one.
          Centring comes from the column: the wrapper is full width and the
          page's px-6 is symmetric, so the art is inset equally on both sides.
          mx-auto is belt-and-braces — a no-op at w-full, but it keeps the art
          centred if a max-width is ever put on the wrapper. */}
      <div className="mx-auto mt-5 w-full">
        {current.cover_full_url ? (
          <img
            src={current.cover_full_url}
            alt=""
            width={1024}
            height={1024}
            decoding="async"
            className="mx-auto aspect-square w-full rounded-[24px] object-cover"
          />
        ) : (
          <div className="mx-auto flex aspect-square w-full items-center justify-center rounded-[24px] bg-surface-2">
            <AudioLines aria-hidden="true" size={64} className="text-muted" />
          </div>
        )}
      </div>

      <div className="mt-7 flex items-start justify-between gap-4">
        <div className="min-w-0">
          <h1 className="truncate text-[26px] font-extrabold leading-[1.1] tracking-[-0.5px]">
            {current.title}
          </h1>
          <p className="mt-1 truncate text-[15px] text-muted">
            <Link
              href={`/artists/${current.artist_id}`}
              className="underline-offset-2 hover:underline"
            >
              {current.artist_name}
            </Link>
          </p>
        </div>

        {isOwnTrack ? null : (
          <button
            type="button"
            aria-pressed={isFollowing}
            disabled={followingThis}
            onClick={() => toggleFollow(current.artist_id)}
            className={[
              "h-11 shrink-0 rounded-full px-5 text-sm font-extrabold transition-colors disabled:opacity-50",
              isFollowing
                ? "bg-surface-2 text-text"
                : "border-2 border-accent-text text-accent-text",
            ].join(" ")}
          >
            {isFollowing ? "Following" : "Follow"}
          </button>
        )}
      </div>

      <div className="mt-3.5 flex flex-wrap gap-2">
        <span className="rounded-full bg-surface-2 px-2.5 py-[5px] text-[12px] font-bold">
          {current.genre}
        </span>
        {isNewThisWeek(current.created_at) ? (
          <span className="rounded-full bg-surface-2 px-2.5 py-[5px] text-[12px] font-bold">
            New this week
          </span>
        ) : null}
      </div>

      {unavailable ? (
        <p
          role="alert"
          className="mt-4 rounded-input border border-danger px-4 py-3 text-[13px] leading-[1.45] text-danger"
        >
          This track&rsquo;s audio is unavailable right now.
        </p>
      ) : null}

      <div className="mt-7">
        <SeekBar
          position={position}
          duration={duration}
          onSeek={seek}
          disabled={unavailable}
        />
      </div>

      <div className="mt-5 flex items-center justify-center gap-7">
        <button
          type="button"
          aria-label="Previous track"
          onClick={previous}
          className="flex size-14 items-center justify-center text-text"
        >
          <SkipBack
            aria-hidden="true"
            size={28}
            fill="currentColor"
            strokeWidth={0}
          />
        </button>

        <button
          type="button"
          aria-label={playing ? "Pause" : "Play"}
          onClick={toggle}
          disabled={unavailable}
          className="flex size-[72px] items-center justify-center rounded-full bg-accent-fill text-on-accent disabled:opacity-50"
        >
          {playing ? (
            <Pause aria-hidden="true" size={32} fill="currentColor" strokeWidth={0} />
          ) : (
            <Play aria-hidden="true" size={32} fill="currentColor" strokeWidth={0} />
          )}
        </button>

        <button
          type="button"
          aria-label="Next track"
          onClick={next}
          className="flex size-14 items-center justify-center text-text"
        >
          <SkipForward
            aria-hidden="true"
            size={28}
            fill="currentColor"
            strokeWidth={0}
          />
        </button>
      </div>

      <div className="mt-5 flex justify-center">
        <button
          type="button"
          aria-pressed={isSaved}
          disabled={savingThis}
          onClick={() => toggleSaved(current.id)}
          className="flex h-12 items-center gap-2 rounded-full bg-surface-2 px-4 text-sm font-bold text-accent-text disabled:opacity-50"
        >
          <Heart
            aria-hidden="true"
            size={20}
            strokeWidth={2}
            className={isSaved ? "fill-saved text-saved" : "text-current"}
          />
          {isSaved ? "Saved" : "Save"}
        </button>
      </div>

      {/* Brief, and only after the write actually failed. */}
      {saveError ? (
        <p role="alert" className="mt-3 text-center text-[13px] text-danger">
          {saveError}
        </p>
      ) : null}
      {followError ? (
        <p role="alert" className="mt-1 text-center text-[13px] text-danger">
          {followError}
        </p>
      ) : null}
    </div>
  );
}
