"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import {
  nextIndex,
  nextIndexWithoutWrap,
  previousIndex,
  type PlayerTrack,
} from "@/components/player/queue";
import { createClient } from "@/lib/supabase/client";
import {
  ENGAGEMENT_ERROR_MS,
  PLAY_COUNT_AFTER_SECONDS,
  PLAY_REPORT_WINDOW_MS,
} from "@/lib/tracks/constants";
import { recordPlay } from "@/lib/tracks/plays";
import {
  listSavedTrackIds,
  saveTrack,
  unsaveTrack,
} from "@/lib/social/saves";
import {
  followArtist,
  listFollowedArtistIds,
  unfollowArtist,
} from "@/lib/social/follows";

/**
 * The player.
 *
 * One <audio> element lives here, mounted once by the shell layout, so
 * playback survives every tab change and the Now Playing screen. Pages never
 * own audio; they hand this provider a queue and ask it to play something.
 *
 * The rules that matter:
 *
 *   * Exactly one effect touches `audio.src`, keyed on the current track id
 *     alone. Play, pause and seek are not in that dependency list, so none of
 *     them reload the source and a pause always resumes where it stopped.
 *   * play() is called from the tap handler, not from an effect. iOS only
 *     honours it while user activation is live.
 *   * A signed URL lives 3600 s. If playback fails *after* it had been
 *     working, the URL has probably expired: re-request it once and resume at
 *     the saved position. A failure before the first play means the URL never
 *     worked, and retrying cannot help.
 */

type PlayerContextValue = {
  queue: PlayerTrack[];
  current: PlayerTrack | null;
  /** The signed-in member, so the UI can hide Follow on their own tracks. */
  userId: string | null;
  /**
   * Where the queue came from, for the Now Playing header. The feed passes
   * "Fresh from campus", or that plus the genre it is filtered to.
   */
  sourceLabel: string;
  playing: boolean;
  position: number;
  duration: number;
  unavailable: boolean;

  savedIds: ReadonlySet<string>;
  followedIds: ReadonlySet<string>;
  /** Tracks whose save write is in flight — the heart shows a pending state. */
  pendingSaveIds: ReadonlySet<string>;
  pendingFollowIds: ReadonlySet<string>;
  saveError: string | null;
  followError: string | null;

  /** Replaces the queue. Called by the feed with what it is showing. */
  setQueue: (tracks: PlayerTrack[], label: string) => void;
  /** Loads a track and starts it. Safe to call inside a click handler. */
  play: (trackId: string) => void;
  toggle: () => void;
  next: () => void;
  previous: () => void;
  seek: (seconds: number) => void;
  /** Any track, from a row heart or the Now Playing button. */
  toggleSaved: (trackId: string) => void;
  toggleFollow: (artistId: string) => void;
};

const PlayerContext = createContext<PlayerContextValue | null>(null);

export function usePlayer(): PlayerContextValue {
  const value = useContext(PlayerContext);
  if (!value) {
    throw new Error("usePlayer must be used inside <PlayerProvider>.");
  }
  return value;
}

export function PlayerProvider({ children }: { children: React.ReactNode }) {
  const audioRef = useRef<HTMLAudioElement | null>(null);

  const [queue, setQueueState] = useState<PlayerTrack[]>([]);
  const [currentId, setCurrentId] = useState<string | null>(null);
  const [userId, setUserId] = useState<string | null>(null);
  const [playing, setPlaying] = useState(false);
  const [position, setPosition] = useState(0);
  const [duration, setDuration] = useState(0);
  const [unavailable, setUnavailable] = useState(false);
  const [sourceLabel, setSourceLabel] = useState("Fresh from campus");

  const [savedIds, setSavedIdsState] = useState<Set<string>>(new Set());
  const [followedIds, setFollowedIdsState] = useState<Set<string>>(new Set());
  const [pendingSaveIds, setPendingSaveIdsState] = useState<Set<string>>(
    new Set(),
  );
  const [pendingFollowIds, setPendingFollowIdsState] = useState<Set<string>>(
    new Set(),
  );
  const [saveError, setSaveError] = useState<string | null>(null);
  const [followError, setFollowError] = useState<string | null>(null);

  // --- refs mirroring state, for callbacks that must not be re-created ------
  const queueRef = useRef<PlayerTrack[]>([]);
  const queueSignatureRef = useRef<string>("");
  const sourceLabelRef = useRef("Fresh from campus");
  const currentIdRef = useRef<string | null>(null);
  const savedIdsRef = useRef<Set<string>>(new Set());
  const followedIdsRef = useRef<Set<string>>(new Set());
  const pendingSaveIdsRef = useRef<Set<string>>(new Set());
  const pendingFollowIdsRef = useRef<Set<string>>(new Set());

  // --- playback internals ---------------------------------------------------
  /** Which track is loaded into the element. Read synchronously on tap. */
  const loadedIdRef = useRef<string | null>(null);
  /** Set while we deliberately clear the source; the empty-src error is ours. */
  const clearingRef = useRef(false);
  /** Whether the current track ever reached playing — gates the retry. */
  const hasPlayedRef = useRef(false);
  /** Tracks that have already spent their one retry. */
  const retryUsedRef = useRef<Set<string>>(new Set());
  /** Position to restore after a retry reloads the source. */
  const resumeAtRef = useRef(0);
  /** Wall-clock seconds of playback for the current track. */
  const accumulatedRef = useRef(0);
  /**
   * Tracks already reported, and when. A Map rather than a Set because the
   * entry goes stale: after PLAY_REPORT_WINDOW_MS the database would accept a
   * new play, so the memory has to expire too.
   */
  const recordedRef = useRef<Map<string, number>>(new Map());

  /**
   * The track loaded into the element, held as a snapshot rather than looked
   * up in the queue.
   *
   * This matters when the genre filter changes under a playing track: the new
   * queue may not contain that track at all, and a lookup would return null —
   * the mini-player would vanish and Now Playing would say "nothing playing"
   * while the audio carried on. The snapshot keeps the UI describing what is
   * actually playing; the queue is consulted only for next and previous.
   */
  const [current, setCurrent] = useState<PlayerTrack | null>(null);

  // -------------------------------------------------------------------------
  // Queue
  // -------------------------------------------------------------------------
  const setQueue = useCallback((tracks: PlayerTrack[], label: string) => {
    const signature = tracks.map((track) => track.id).join(",");

    const sameTracks = signature === queueSignatureRef.current;
    const sameLabel = label === sourceLabelRef.current;

    if (sameTracks && sameLabel) return;

    // The list is only replaced when it actually changed, so `current` keeps
    // its identity and nothing downstream re-runs. The label is independent:
    // switching filter can rename the source without altering the queue.
    if (!sameTracks) {
      queueSignatureRef.current = signature;
      queueRef.current = tracks;
      setQueueState(tracks);
    }

    if (!sameLabel) {
      sourceLabelRef.current = label;
      setSourceLabel(label);
    }
  }, []);

  // -------------------------------------------------------------------------
  // Starting a track
  // -------------------------------------------------------------------------
  const start = useCallback((trackId: string) => {
    const audio = audioRef.current;
    if (!audio) return;

    const track = queueRef.current.find((item) => item.id === trackId);
    if (!track) return;

    // A replay more than the reporting window after the last report is a new
    // play — record_play() would accept it — so forget the earlier one and let
    // it be counted again. Inside the window the memory stands: the database
    // would ignore the call anyway.
    const recordedAt = recordedRef.current.get(trackId);
    if (
      recordedAt !== undefined &&
      Date.now() - recordedAt >= PLAY_REPORT_WINDOW_MS
    ) {
      recordedRef.current.delete(trackId);
    }

    clearingRef.current = false;
    setUnavailable(false);

    // `audio.error` non-null means the last load failed — for example a retry
    // that also failed. Tapping the same track again deserves a fresh load
    // rather than a play() on a broken element.
    const needsLoad = loadedIdRef.current !== trackId || audio.error !== null;

    if (needsLoad) {
      loadedIdRef.current = trackId;
      // Set the source synchronously, inside the gesture, so iOS has something
      // to play the moment play() is called.
      audio.src = `/api/play/${trackId}`;

      currentIdRef.current = trackId;
      setCurrentId(trackId);
      setCurrent(track);
      setPosition(0);
      setDuration(0);

      hasPlayedRef.current = false;
      accumulatedRef.current = 0;
      resumeAtRef.current = 0;
      retryUsedRef.current.delete(trackId);
      // recordedRef is NOT cleared here. Whether this track may be reported
      // again depends on how long ago it was reported, which the check above
      // has already decided.
    }

    void audio.play().catch(() => {
      // Refused autoplay, or a load that failed before it began. The error
      // handler decides whether that becomes "unavailable".
      setPlaying(false);
    });
  }, []);

  const play = useCallback(
    (trackId: string) => {
      start(trackId);
    },
    [start],
  );

  const toggle = useCallback(() => {
    const audio = audioRef.current;
    if (!audio || !currentIdRef.current) return;

    if (audio.paused) {
      // Resume: no src assignment, so the position is kept.
      void audio.play().catch(() => setPlaying(false));
    } else {
      audio.pause();
    }
  }, []);

  const next = useCallback(() => {
    const index = nextIndex(queueRef.current, currentIdRef.current);
    if (index === -1) return;
    start(queueRef.current[index].id);
  }, [start]);

  const previous = useCallback(() => {
    const index = previousIndex(queueRef.current, currentIdRef.current);
    if (index === -1) return;
    start(queueRef.current[index].id);
  }, [start]);

  const seek = useCallback((seconds: number) => {
    const audio = audioRef.current;
    if (!audio) return;

    const limit = Number.isFinite(audio.duration) ? audio.duration : seconds;
    audio.currentTime = Math.min(Math.max(seconds, 0), limit);
    setPosition(audio.currentTime);
  }, []);

  // -------------------------------------------------------------------------
  // The only effect that touches audio.src. Keyed on the track id and nothing
  // else — play, pause and seek must never reload the source.
  // -------------------------------------------------------------------------
  useEffect(() => {
    const audio = audioRef.current;
    if (!audio) return;

    if (!currentId) {
      clearingRef.current = true;
      audio.removeAttribute("src");
      audio.load();
      setCurrent(null);
      return;
    }

    const wanted = `/api/play/${currentId}`;

    // start() has usually set this already, inside the tap. Only assign when
    // it is wrong: assigning the same src again restarts from zero.
    if (audio.src !== new URL(wanted, window.location.href).href) {
      audio.src = wanted;
    }
  }, [currentId]);

  // -------------------------------------------------------------------------
  // Element events
  // -------------------------------------------------------------------------
  const handleTimeUpdate = useCallback(() => {
    const audio = audioRef.current;
    if (!audio) return;

    setPosition(audio.currentTime);
    if (Number.isFinite(audio.duration) && audio.duration > 0) {
      setDuration(audio.duration);
    }
  }, []);

  const handleLoadedMetadata = useCallback(() => {
    const audio = audioRef.current;
    if (!audio) return;

    if (Number.isFinite(audio.duration) && audio.duration > 0) {
      setDuration(audio.duration);
    }

    // A retry reloads the source, which resets the position to zero. Put it
    // back where the person was and carry on.
    if (resumeAtRef.current > 0) {
      const resumeAt = resumeAtRef.current;
      resumeAtRef.current = 0;

      try {
        audio.currentTime = resumeAt;
        setPosition(resumeAt);
      } catch {
        // The media may not be seekable yet; playing from the start is an
        // acceptable fallback.
      }

      void audio.play().catch(() => setPlaying(false));
    }
  }, []);

  const handlePlay = useCallback(() => {
    hasPlayedRef.current = true;
    setPlaying(true);
  }, []);

  const handlePause = useCallback(() => {
    // A pause event can arrive just after a new source has started playing.
    // Trust the element over the event.
    const audio = audioRef.current;
    if (audio && !audio.paused) return;
    setPlaying(false);
  }, []);

  const handleEnded = useCallback(() => {
    const id = loadedIdRef.current;

    if (id) {
      // The end of the track counts as a play, whichever came first.
      if (!recordedRef.current.has(id)) {
        void recordPlay(id);
      }

      // A finished track is forgotten, so playing it again later in the same
      // session is reported again instead of being suppressed by the memory of
      // the first play.
      recordedRef.current.delete(id);
    }

    setPlaying(false);
    setPosition(0);
    accumulatedRef.current = 0;

    // Auto-advance only when something follows. At the end of the queue the
    // player stops: it does not wrap, and a one-track queue does not replay
    // itself. Manual next and previous still wrap — those are a person asking
    // for something, not a timer deciding.
    const nextAt = nextIndexWithoutWrap(
      queueRef.current,
      currentIdRef.current,
    );

    if (nextAt === -1) {
      // Rewind the element so pressing play starts this track again rather
      // than sitting at its final sample.
      const audio = audioRef.current;
      if (audio) {
        try {
          audio.currentTime = 0;
        } catch {
          // Nothing to rewind if the media is gone; the state is already 0.
        }
      }
      return;
    }

    start(queueRef.current[nextAt].id);
  }, [start]);

  const handleError = useCallback(() => {
    // Our own clear is not a failure. Consume the flag so the next real error
    // is reported normally.
    if (clearingRef.current) {
      clearingRef.current = false;
      return;
    }

    const audio = audioRef.current;
    const id = loadedIdRef.current;
    if (!audio || !id) return;

    // Only a track that had been playing can have hit an expired URL. Before
    // the first play, an error means the URL never worked and a retry would
    // simply fail again.
    if (hasPlayedRef.current && !retryUsedRef.current.has(id)) {
      retryUsedRef.current.add(id);
      resumeAtRef.current = audio.currentTime;

      // The route answers with a no-store redirect, but some browsers still
      // serve a same-URL reload from memory. The query string makes it a
      // different URL, which forces the request.
      audio.src = `/api/play/${id}?r=1`;

      // preload="none" means assigning src on its own fetches nothing. load()
      // starts the request now, and play() keeps the intent alive, so the
      // retry does not sit waiting for a metadata event that would never come.
      // The position is restored in handleLoadedMetadata.
      audio.load();
      void audio.play().catch(() => {
        // Refused before the media was ready, or autoplay blocked. The
        // loadedmetadata handler resumes at the saved position either way.
      });

      return;
    }

    setUnavailable(true);
    setPlaying(false);
  }, []);

  // -------------------------------------------------------------------------
  // Play reporting: 30 seconds of playback, or the end of the track.
  //
  // Wall-clock while playing, so pausing freezes the counter and seeking does
  // not inflate it. record_play() ignores repeats inside 30 minutes anyway;
  // recordedRef just avoids pointless calls.
  // -------------------------------------------------------------------------
  useEffect(() => {
    if (!playing || !currentId) return;

    const trackId = currentId;
    const startedAt = Date.now() - accumulatedRef.current * 1000;

    const timer = window.setInterval(() => {
      accumulatedRef.current = (Date.now() - startedAt) / 1000;

      if (
        accumulatedRef.current >= PLAY_COUNT_AFTER_SECONDS &&
        !recordedRef.current.has(trackId)
      ) {
        recordedRef.current.set(trackId, Date.now());
        void recordPlay(trackId);
      }
    }, 1000);

    return () => window.clearInterval(timer);
  }, [playing, currentId]);

  // -------------------------------------------------------------------------
  // Media Session: lock screen, headphone buttons, car controls.
  // -------------------------------------------------------------------------
  useEffect(() => {
    if (typeof navigator === "undefined" || !("mediaSession" in navigator)) {
      return;
    }

    if (!current || typeof MediaMetadata === "undefined") {
      navigator.mediaSession.metadata = null;
      return;
    }

    navigator.mediaSession.metadata = new MediaMetadata({
      title: current.title,
      artist: current.artist_name,
      album: "Ohun",
      artwork: current.cover_full_url
        ? [
            {
              src: current.cover_full_url,
              sizes: "1024x1024",
              type: "image/webp",
            },
          ]
        : [],
    });
  }, [current]);

  useEffect(() => {
    if (typeof navigator === "undefined" || !("mediaSession" in navigator)) {
      return;
    }

    const session = navigator.mediaSession;

    /**
     * setActionHandler throws NotSupportedError for an action the browser does
     * not know. Safari, in particular, does not implement every action Chrome
     * does — one unsupported name must not take the rest of the handlers down
     * with it.
     */
    function setHandler(
      action: MediaSessionAction,
      handler: MediaSessionActionHandler | null,
    ) {
      try {
        session.setActionHandler(action, handler);
      } catch {
        // Action unsupported here; the others still work.
      }
    }

    setHandler("play", () => {
      void audioRef.current?.play().catch(() => setPlaying(false));
    });
    setHandler("pause", () => {
      audioRef.current?.pause();
    });
    setHandler("nexttrack", next);
    setHandler("previoustrack", previous);
    setHandler("seekto", (details) => {
      if (typeof details.seekTime === "number") seek(details.seekTime);
    });
    setHandler("seekbackward", (details) => {
      const audio = audioRef.current;
      if (!audio) return;
      seek(audio.currentTime - (details.seekOffset ?? 10));
    });
    setHandler("seekforward", (details) => {
      const audio = audioRef.current;
      if (!audio) return;
      seek(audio.currentTime + (details.seekOffset ?? 10));
    });

    return () => {
      for (const action of [
        "play",
        "pause",
        "nexttrack",
        "previoustrack",
        "seekto",
        "seekbackward",
        "seekforward",
      ] as const) {
        setHandler(action, null);
      }
    };
  }, [next, previous, seek]);

  useEffect(() => {
    if (typeof navigator === "undefined" || !("mediaSession" in navigator)) {
      return;
    }
    navigator.mediaSession.playbackState = playing ? "playing" : "paused";
  }, [playing]);

  // -------------------------------------------------------------------------
  // Saved and followed ids, loaded once when the shell mounts.
  //
  // These are the caller's own rows, so RLS does the scoping. If the read
  // fails the sets stay empty and the buttons still work — a write that
  // collides with an existing row is treated as success by the libs.
  // -------------------------------------------------------------------------
  useEffect(() => {
    let cancelled = false;

    void (async () => {
      const [saved, followed] = await Promise.all([
        listSavedTrackIds(),
        listFollowedArtistIds(),
      ]);

      if (cancelled) return;

      if (saved.ok) {
        const next = new Set(saved.ids);
        savedIdsRef.current = next;
        setSavedIdsState(next);
      }

      if (followed.ok) {
        const next = new Set(followed.ids);
        followedIdsRef.current = next;
        setFollowedIdsState(next);
      }
    })();

    // The caller's own id, so Now Playing can hide Follow on their own track
    // rather than letting the database refuse it.
    void (async () => {
      const supabase = createClient();
      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!cancelled) setUserId(user?.id ?? null);
    })();

    return () => {
      cancelled = true;
    };
  }, []);

  // -------------------------------------------------------------------------
  // Save / follow
  // -------------------------------------------------------------------------
  const showSaveError = useCallback((message: string) => {
    setSaveError(message);
    window.setTimeout(() => setSaveError(null), ENGAGEMENT_ERROR_MS);
  }, []);

  const showFollowError = useCallback((message: string) => {
    setFollowError(message);
    window.setTimeout(() => setFollowError(null), ENGAGEMENT_ERROR_MS);
  }, []);

  const toggleSaved = useCallback(
    (trackId: string) => {
      if (pendingSaveIdsRef.current.has(trackId)) return;

      const wasSaved = savedIdsRef.current.has(trackId);

      const pending = new Set(pendingSaveIdsRef.current);
      pending.add(trackId);
      pendingSaveIdsRef.current = pending;
      setPendingSaveIdsState(pending);

      void (async () => {
        const result = wasSaved
          ? await unsaveTrack(trackId)
          : await saveTrack(trackId);

        const settled = new Set(pendingSaveIdsRef.current);
        settled.delete(trackId);
        pendingSaveIdsRef.current = settled;
        setPendingSaveIdsState(settled);

        if (!result.ok) {
          showSaveError(result.error);
          return;
        }

        // Flip on confirmation, not on hope.
        const next = new Set(savedIdsRef.current);
        if (wasSaved) next.delete(trackId);
        else next.add(trackId);

        savedIdsRef.current = next;
        setSavedIdsState(next);
      })();
    },
    [showSaveError],
  );

  const toggleFollow = useCallback(
    (artistId: string) => {
      if (pendingFollowIdsRef.current.has(artistId)) return;

      const wasFollowing = followedIdsRef.current.has(artistId);

      const pending = new Set(pendingFollowIdsRef.current);
      pending.add(artistId);
      pendingFollowIdsRef.current = pending;
      setPendingFollowIdsState(pending);

      void (async () => {
        const result = wasFollowing
          ? await unfollowArtist(artistId)
          : await followArtist(artistId);

        const settled = new Set(pendingFollowIdsRef.current);
        settled.delete(artistId);
        pendingFollowIdsRef.current = settled;
        setPendingFollowIdsState(settled);

        if (!result.ok) {
          showFollowError(result.error);
          return;
        }

        const next = new Set(followedIdsRef.current);
        if (wasFollowing) next.delete(artistId);
        else next.add(artistId);

        followedIdsRef.current = next;
        setFollowedIdsState(next);
      })();
    },
    [showFollowError],
  );

  // -------------------------------------------------------------------------
  // Keep the id ref in step with state, for handlers created before a render.
  // -------------------------------------------------------------------------
  useEffect(() => {
    currentIdRef.current = currentId;
  }, [currentId]);

  const value = useMemo<PlayerContextValue>(
    () => ({
      queue,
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
      setQueue,
      play,
      toggle,
      next,
      previous,
      seek,
      toggleSaved,
      toggleFollow,
    }),
    [
      queue,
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
      setQueue,
      play,
      toggle,
      next,
      previous,
      seek,
      toggleSaved,
      toggleFollow,
    ],
  );

  return (
    <PlayerContext.Provider value={value}>
      <audio
        ref={audioRef}
        onTimeUpdate={handleTimeUpdate}
        onLoadedMetadata={handleLoadedMetadata}
        onPlay={handlePlay}
        onPause={handlePause}
        onEnded={handleEnded}
        onError={handleError}
        preload="none"
      />
      {children}
    </PlayerContext.Provider>
  );
}
