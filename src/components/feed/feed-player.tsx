"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Pause, Play, AlertCircle, AudioLines } from "lucide-react";

const UNAVAILABLE_MESSAGE = "This track's audio is unavailable right now.";

type NowPlayingTrack = {
  id: string;
  title: string;
  artist_name: string;
  cover_url: string | null;
};

type FeedPlayerProps = {
  /**
   * Every track in the feed, newest first — the hero included, because the
   * hero is just the newest entry. There is deliberately no separate hero
   * prop: a second list is what let the newest track be looked up twice.
   */
  tracks: NowPlayingTrack[];
};

/**
 * The feed player.
 *
 * Playback flow:
 *   1. A track is selected (row tap, or the hero's play button).
 *   2. The source is set to `/api/play/[id]`, which redirects to a signed URL.
 *   3. play() is called from the tap handler, while the gesture is live.
 *
 * Two rules keep the transport honest:
 *
 *   * Exactly one effect touches `audio.src`, and it depends on the track id
 *     alone. Play and pause are not in that dependency list, so neither can
 *     reload the source — pausing and resuming continues from the same
 *     position instead of restarting the track.
 *   * play() is called from the tap, not from an effect. iOS only honours it
 *     while user activation is still in effect; a play() that runs a tick
 *     later, after a re-render, is refused.
 *
 * The signed URL never enters React state. The element's src is the route URL
 * and the redirect happens at the network level.
 */
export function FeedPlayer({ tracks }: FeedPlayerProps) {
  const audioRef = useRef<HTMLAudioElement | null>(null);

  const [trackId, setTrackId] = useState<string | null>(null);
  const [playing, setPlaying] = useState(false);
  const [unavailable, setUnavailable] = useState(false);
  const [position, setPosition] = useState(0);

  /**
   * Which track is currently loaded into the element. A ref, not state,
   * because the tap handler has to read it synchronously — state would still
   * hold the previous render's value at the moment of the tap.
   */
  const loadedIdRef = useRef<string | null>(null);

  /**
   * True while we are deliberately clearing the source. Setting an empty src
   * and calling load() makes the browser fire an error event; that is not a
   * playback failure and must not put "unavailable" on screen.
   */
  const clearingRef = useRef(false);

  const currentTrack = trackId
    ? tracks.find((t) => t.id === trackId) ?? null
    : null;

  // -------------------------------------------------------------------------
  // The only effect that touches audio.src. Depends on the track id and
  // nothing else — see the note in the component comment.
  // -------------------------------------------------------------------------
  useEffect(() => {
    const audio = audioRef.current;
    if (!audio) return;

    if (!trackId) {
      // removeAttribute + load() is the documented way to release the media
      // and stop the network. Assigning "" is not the same thing: some
      // browsers resolve it against the page URL and fetch the document.
      clearingRef.current = true;
      audio.removeAttribute("src");
      audio.load();
      return;
    }

    const wanted = `/api/play/${trackId}`;

    // The tap handler sets this synchronously so play() can follow it inside
    // the gesture. Only assign here if it is not already right: assigning the
    // same src again restarts playback from zero.
    if (audio.src !== new URL(wanted, window.location.href).href) {
      audio.src = wanted;
    }
  }, [trackId]);

  /**
   * Starts or resumes a track, from inside the tap that asked for it.
   *
   * Same track: nothing is reloaded, play() simply resumes where it paused.
   * New track: the source is set synchronously first, then play(), so iOS has
   * something loaded by the time it evaluates the gesture.
   */
  const startTrack = useCallback((nextId: string) => {
    const audio = audioRef.current;
    if (!audio) return;

    clearingRef.current = false;
    setUnavailable(false);

    if (loadedIdRef.current !== nextId) {
      loadedIdRef.current = nextId;
      audio.src = `/api/play/${nextId}`;
      setTrackId(nextId);
      setPosition(0);
    }

    void audio.play().catch(() => {
      // Autoplay refused, or the file did not load. The error handler decides
      // whether this becomes "unavailable"; here we only drop the play icon
      // back so it does not claim to be playing.
      setPlaying(false);
    });
  }, []);

  // Row taps: FeedTrackRow dispatches this synchronously inside the click, so
  // play() still runs within the gesture.
  useEffect(() => {
    const onPlayTrack = (event: Event) => {
      const detail = (event as CustomEvent<string>).detail;
      if (typeof detail === "string") startTrack(detail);
    };

    window.addEventListener("play-track", onPlayTrack);
    return () => window.removeEventListener("play-track", onPlayTrack);
  }, [startTrack]);

  // The hero renders on the server, so its button carries the track id as a
  // data attribute and the click is picked up here.
  useEffect(() => {
    const onClick = (event: MouseEvent) => {
      const target = event.target as HTMLElement | null;
      const button = target?.closest(
        "[data-play-track-id]",
      ) as HTMLElement | null;
      if (!button) return;

      event.preventDefault();
      const id = button.dataset.playTrackId;
      if (id) startTrack(id);
    };

    document.addEventListener("click", onClick);
    return () => document.removeEventListener("click", onClick);
  }, [startTrack]);

  // -------------------------------------------------------------------------
  // Element events. None of these touch src.
  // -------------------------------------------------------------------------
  const handleTimeUpdate = useCallback(() => {
    const audio = audioRef.current;
    if (!audio || !audio.duration) return;
    setPosition(audio.currentTime / audio.duration);
  }, []);

  const handleEnded = useCallback(() => {
    setPlaying(false);
    setPosition(0);
  }, []);

  const handleError = useCallback(() => {
    // A deliberate clear is not a failure. Consume the flag so the next real
    // error is reported normally.
    if (clearingRef.current) {
      clearingRef.current = false;
      return;
    }

    setUnavailable(true);
    setPlaying(false);
  }, []);

  const handlePlay = useCallback(() => setPlaying(true), []);

  const handlePause = useCallback(() => {
    // A pause event can arrive just after a new source has started playing.
    // Trust the element over the event: if it is playing, stay playing.
    const audio = audioRef.current;
    if (audio && !audio.paused) return;
    setPlaying(false);
  }, []);

  const togglePlay = useCallback(() => {
    const audio = audioRef.current;
    if (!audio || unavailable) return;

    if (audio.paused) {
      // Resume: no src assignment, so the position is kept.
      void audio.play().catch(() => setPlaying(false));
    } else {
      audio.pause();
    }
  }, [unavailable]);

  if (!currentTrack) return null;

  const coverUrl = currentTrack.cover_url;

  return (
    <div className="relative mx-3 mb-2 flex h-[60px] shrink-0 items-center gap-3 overflow-hidden rounded-[16px] bg-surface-3 px-2">
      <audio
        ref={audioRef}
        onTimeUpdate={handleTimeUpdate}
        onEnded={handleEnded}
        onError={handleError}
        onPlay={handlePlay}
        onPause={handlePause}
        preload="none"
      />

      {coverUrl ? (
        <img
          src={coverUrl}
          alt=""
          width={44}
          height={44}
          loading="lazy"
          decoding="async"
          className="size-11 shrink-0 rounded-[8px] object-cover"
        />
      ) : (
        <div className="flex size-11 shrink-0 items-center justify-center rounded-[8px] bg-surface-2">
          <AudioLines aria-hidden="true" size={20} className="text-muted" />
        </div>
      )}

      <div className="min-w-0 flex-1">
        {unavailable ? (
          <p className="flex items-center gap-1 truncate text-sm text-danger">
            <AlertCircle aria-hidden="true" size={14} className="shrink-0" />
            {UNAVAILABLE_MESSAGE}
          </p>
        ) : (
          <>
            <p className="truncate text-sm font-bold">{currentTrack.title}</p>
            <p className="truncate text-xs text-muted">
              {currentTrack.artist_name}
            </p>
          </>
        )}
      </div>

      {!unavailable && (
        <button
          type="button"
          aria-label={playing ? "Pause" : "Play"}
          onClick={togglePlay}
          className="flex size-11 shrink-0 items-center justify-center rounded-full bg-accent-fill text-on-accent"
        >
          {playing ? (
            <Pause aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
          ) : (
            <Play aria-hidden="true" size={22} fill="currentColor" strokeWidth={0} />
          )}
        </button>
      )}

      {/* Progress bar */}
      <div
        aria-hidden="true"
        className="absolute bottom-0 left-0 h-[3px] bg-accent-fill transition-[width] duration-150"
        style={{ width: `${Math.round(position * 100)}%` }}
      />
    </div>
  );
}
