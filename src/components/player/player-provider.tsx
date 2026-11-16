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
import { freshOrder } from "@/lib/ambient/order";
import { recordAmbientPlay } from "@/lib/ambient/plays";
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

  /**
   * The music band on the matches screen. See enterAmbient() below for the
   * rules; everything about it is here because the band must reuse THIS
   * <audio> element, the one iOS has already unlocked with an earlier tap.
   */
  ambient: AmbientControls;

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
  /**
   * Called after the member blocks an artist (0029). The database has already
   * deleted the follow and will refuse their tracks from now on; this makes the
   * player agree at once instead of on the next load: the follow is dropped, the
   * artist's tracks leave the queue, and a track of theirs that is playing is
   * stopped. In the matches band it is also removed from the next shuffle and
   * from the feed queue the band will put back, and a track of theirs playing in
   * the band is skipped to the next one rather than stopped.
   */
  forgetArtist: (artistId: string) => void;
};

type AmbientControls = {
  /** Ambient owns the player. The mini-player hides while this is true. */
  active: boolean;
  /** The browser refused play(): the band shows "Tap to play". */
  blocked: boolean;
  /** The queue ran out and could not be refilled, or tracks kept failing. */
  stalled: boolean;
  /**
   * Takes the player over, but ONLY when nothing is playing. Returns false —
   * and changes nothing — when feed audio is playing, when the queue is empty,
   * or when there is no player. Tries play() once, outside any tap, so the
   * browser may refuse; that is the blocked state, not an error.
   */
  enter: (
    tracks: PlayerTrack[],
    refill: () => Promise<PlayerTrack[] | null>,
  ) => boolean;
  /** Hands the player back: pauses, and restores the feed queue PAUSED. */
  exit: () => void;
  /**
   * Leaves ambient mode WITHOUT stopping anything, for the one case where the
   * member has chosen to follow the music somewhere: the artist link in the
   * band. The track keeps playing where it is, as a feed play from this moment.
   * See handoffAmbient() for exactly what that means.
   */
  handoff: () => void;
  /** The "Tap to play" button: resumes a blocked band, or retries a stalled one. */
  tapToPlay: () => void;
  /**
   * For the ✓ and ✗ handlers. Resumes ONLY while the band is blocked, so a
   * member who pressed pause is never restarted by swiping.
   */
  resumeIfBlocked: () => void;
};

/** Shown nowhere yet; it labels the queue for Now Playing and the logs. */
const AMBIENT_LABEL = "Music while you match";

/**
 * Consecutive tracks that may fail to load before the band gives up and says
 * so, rather than hammering the refill in a loop.
 */
const MAX_AMBIENT_FAILURES = 3;

/** Dedupe memory is per source, so an ambient report never hides a feed one. */
function recordKey(mode: "feed" | "ambient", trackId: string): string {
  return `${mode}:${trackId}`;
}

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

  const [ambientActive, setAmbientActive] = useState(false);
  const [ambientBlocked, setAmbientBlocked] = useState(false);
  const [ambientStalled, setAmbientStalled] = useState(false);

  /**
   * Bumped to make the play-reporting effect start over. That effect captures
   * its start time when it begins, so resetting accumulatedRef alone would not
   * reset a counter that is already running; only a new run of the effect does.
   */
  const [counterEpoch, setCounterEpoch] = useState(0);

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

  // --- ambient mode ---------------------------------------------------------
  /** Which source a play is reported as, and which dedupe memory it uses. */
  const modeRef = useRef<"feed" | "ambient">("feed");
  /** What the feed had loaded when ambient took over, to put back on exit. */
  const savedFeedRef = useRef<{
    queue: PlayerTrack[];
    label: string;
    current: PlayerTrack | null;
    position: number;
  } | null>(null);
  /** Mirrors `current` for callbacks created before a render. */
  const currentSnapshotRef = useRef<PlayerTrack | null>(null);
  const refillRef = useRef<(() => Promise<PlayerTrack[] | null>) | null>(null);
  /** The next shuffle, fetched while the last tracks of this one play. */
  const prefetchedRef = useRef<PlayerTrack[] | null>(null);
  const prefetchingRef = useRef(false);
  const ambientBlockedRef = useRef(false);
  const ambientStalledRef = useRef(false);
  const ambientFailuresRef = useRef(0);
  /**
   * Where to put a restored feed track once its metadata loads. It is applied
   * WITHOUT calling play(): restoring the feed must never resume it.
   */
  const restoreAtRef = useRef(0);
  /**
   * The track that was handed over from ambient, until a different one starts.
   * Its end-of-track report is held to the same 30 seconds of FEED playback as
   * any other, so a handoff a few seconds before the end cannot be counted as
   * a deliberate play.
   */
  const handoffTrackRef = useRef<string | null>(null);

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
  // Ambient: fetching the next shuffle early
  //
  // Started while the last two tracks of a queue play, so that when the queue
  // runs out the next one is already in hand and the music carries on in the
  // same breath — an awaited network call between two tracks is where iOS
  // might decide the page is no longer allowed to play.
  // -------------------------------------------------------------------------
  const prefetchAmbient = useCallback(() => {
    const refill = refillRef.current;
    if (!refill || prefetchingRef.current || prefetchedRef.current) return;

    prefetchingRef.current = true;

    void refill()
      .then((fresh) => {
        if (modeRef.current !== "ambient") return;
        if (fresh && fresh.length > 0) prefetchedRef.current = fresh;
      })
      .catch(() => {
        // The refill at the end of the queue will try again and say so if it
        // fails too.
      })
      .finally(() => {
        prefetchingRef.current = false;
      });
  }, []);

  // -------------------------------------------------------------------------
  // Starting a track
  // -------------------------------------------------------------------------
  const start = useCallback(
    (trackId: string) => {
    const audio = audioRef.current;
    if (!audio) return;

    const track = queueRef.current.find((item) => item.id === trackId);
    if (!track) return;

    // A replay more than the reporting window after the last report is a new
    // play — record_play() would accept it — so forget the earlier one and let
    // it be counted again. Inside the window the memory stands: the database
    // would ignore the call anyway.
    const key = recordKey(modeRef.current, trackId);
    const recordedAt = recordedRef.current.get(key);
    if (
      recordedAt !== undefined &&
      Date.now() - recordedAt >= PLAY_REPORT_WINDOW_MS
    ) {
      recordedRef.current.delete(key);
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
      currentSnapshotRef.current = track;
      setCurrentId(trackId);
      setCurrent(track);
      setPosition(0);
      setDuration(0);

      hasPlayedRef.current = false;
      accumulatedRef.current = 0;
      resumeAtRef.current = 0;
      restoreAtRef.current = 0;
      handoffTrackRef.current = null;
      retryUsedRef.current.delete(trackId);
      // recordedRef is NOT cleared here. Whether this track may be reported
      // again depends on how long ago it was reported, which the check above
      // has already decided.
    }

    // Ambient only: with two or fewer tracks left, start fetching the next
    // shuffle so the queue never runs dry.
    if (modeRef.current === "ambient") {
      const index = queueRef.current.findIndex((item) => item.id === trackId);
      if (index >= queueRef.current.length - 2) prefetchAmbient();
    }

    void audio.play().catch((error: unknown) => {
      // Refused autoplay, or a load that failed before it began. The error
      // handler decides whether that becomes "unavailable".
      setPlaying(false);

      // In ambient mode a refusal is not a fault. The browser wants a tap
      // first, so the band shows "Tap to play". Only NotAllowedError is that:
      // an AbortError is just a newer load replacing this one.
      if (
        modeRef.current === "ambient" &&
        error instanceof DOMException &&
        error.name === "NotAllowedError"
      ) {
        ambientBlockedRef.current = true;
        setAmbientBlocked(true);
      }
    });
    },
    [prefetchAmbient],
  );

  // -------------------------------------------------------------------------
  // Ambient: the queue ran out, or a track would not load
  //
  // Never stop silently, and never loop the same order. The next shuffle is
  // the prefetched one when there is one, and a fresh call when there is not;
  // freshOrder() makes sure it is not the order that just played.
  // -------------------------------------------------------------------------
  const continueAmbient = useCallback(async () => {
    const lastId = loadedIdRef.current;
    const lastArtistId = currentSnapshotRef.current?.artist_id ?? null;
    const previousIds = queueRef.current.map((track) => track.id);

    let fresh = prefetchedRef.current;
    prefetchedRef.current = null;

    if (!fresh) {
      const refill = refillRef.current;
      if (!refill) return;

      try {
        fresh = await refill();
      } catch {
        fresh = null;
      }
    }

    // The member may have left /matches while this was in flight.
    if (modeRef.current !== "ambient") return;

    if (!fresh || fresh.length === 0) {
      ambientStalledRef.current = true;
      setAmbientStalled(true);
      return;
    }

    const ordered = freshOrder(
      previousIds,
      lastId ? { id: lastId, artistId: lastArtistId } : null,
      fresh,
    );
    setQueue(ordered, AMBIENT_LABEL);
    start(ordered[0].id);
  }, [setQueue, start]);

  // -------------------------------------------------------------------------
  // Ambient: taking the player over, and giving it back
  // -------------------------------------------------------------------------
  const enterAmbient = useCallback(
    (
      tracks: PlayerTrack[],
      refill: () => Promise<PlayerTrack[] | null>,
    ): boolean => {
      const audio = audioRef.current;
      if (!audio) return false;

      if (modeRef.current === "ambient") return true;

      // Feed audio is PLAYING: the member is already listening to something,
      // so ambient does not start. The mini-player stays and no band shows.
      if (!audio.paused && !audio.ended) return false;

      if (tracks.length === 0) return false;

      savedFeedRef.current = {
        queue: queueRef.current,
        label: sourceLabelRef.current,
        current: currentSnapshotRef.current,
        position: audio.currentTime,
      };

      modeRef.current = "ambient";
      refillRef.current = refill;
      prefetchedRef.current = null;
      prefetchingRef.current = false;
      ambientBlockedRef.current = false;
      ambientStalledRef.current = false;
      ambientFailuresRef.current = 0;

      setAmbientActive(true);
      setAmbientBlocked(false);
      setAmbientStalled(false);

      setQueue(tracks, AMBIENT_LABEL);

      // Outside a tap, so the browser may refuse; start() turns that into the
      // blocked state. A refusal is expected here, not exceptional.
      start(tracks[0].id);

      return true;
    },
    [setQueue, start],
  );

  const exitAmbient = useCallback(() => {
    if (modeRef.current !== "ambient") return;

    modeRef.current = "feed";
    refillRef.current = null;
    prefetchedRef.current = null;
    prefetchingRef.current = false;
    ambientBlockedRef.current = false;
    ambientStalledRef.current = false;
    ambientFailuresRef.current = 0;

    setAmbientActive(false);
    setAmbientBlocked(false);
    setAmbientStalled(false);

    const audio = audioRef.current;
    audio?.pause();
    setPlaying(false);
    accumulatedRef.current = 0;

    const saved = savedFeedRef.current;
    savedFeedRef.current = null;

    if (!saved) return;

    setQueue(saved.queue, saved.label);

    if (saved.current && audio) {
      // Put the feed's track back in the element, PAUSED. preload="none" means
      // assigning the source fetches nothing, and restoreAtRef puts the position
      // back when the member presses play — nothing here ever resumes it.
      const track = saved.current;

      clearingRef.current = false;
      loadedIdRef.current = track.id;
      audio.src = `/api/play/${track.id}`;

      currentIdRef.current = track.id;
      currentSnapshotRef.current = track;
      setCurrentId(track.id);
      setCurrent(track);
      setPosition(saved.position);
      setDuration(0);

      hasPlayedRef.current = false;
      resumeAtRef.current = 0;
      retryUsedRef.current.delete(track.id);
      restoreAtRef.current = saved.position;
    } else {
      // Nothing was loaded before ambient: leave nothing loaded. Clearing the
      // id makes the src effect empty the element.
      loadedIdRef.current = null;
      currentIdRef.current = null;
      currentSnapshotRef.current = null;
      setCurrentId(null);
      setCurrent(null);
    }
  }, [setQueue]);

  /**
   * The member followed the band's artist link, and the music must not stop.
   *
   * From this moment the track is a FEED play:
   *   * ambient mode is switched off, so the mini-player comes back and the
   *     band is gone;
   *   * the track stays loaded, at its position, in whatever play state it was
   *     in — playing keeps playing, and a band the member had paused or the
   *     browser had blocked stays that way, because a navigation is not a
   *     request to start sound;
   *   * the queue is just this track. The feed queue ambient saved on entry is
   *     DISCARDED, not restored: the member left /matches by choosing to follow
   *     this track, and putting an older queue back underneath it would be the
   *     player ignoring that;
   *   * the 30 second counter starts over. Ambient seconds were already
   *     reported, as ambient, and must never count toward record_play().
   *
   * It does nothing to the audio element, which is what keeps it playing.
   */
  const handoffAmbient = useCallback(() => {
    if (modeRef.current !== "ambient") return;

    const track = currentSnapshotRef.current;

    modeRef.current = "feed";
    savedFeedRef.current = null;
    refillRef.current = null;
    prefetchedRef.current = null;
    prefetchingRef.current = false;
    ambientBlockedRef.current = false;
    ambientStalledRef.current = false;
    ambientFailuresRef.current = 0;

    setAmbientActive(false);
    setAmbientBlocked(false);
    setAmbientStalled(false);

    if (track) setQueue([track], track.artist_name);

    accumulatedRef.current = 0;
    handoffTrackRef.current = track?.id ?? null;
    setCounterEpoch((epoch) => epoch + 1);
  }, [setQueue]);

  const tapToPlay = useCallback(() => {
    if (modeRef.current !== "ambient") return;

    if (ambientStalledRef.current) {
      ambientStalledRef.current = false;
      ambientFailuresRef.current = 0;
      setAmbientStalled(false);
      void continueAmbient();
      return;
    }

    const id = currentIdRef.current;
    if (id) start(id);
  }, [continueAmbient, start]);

  const resumeIfBlocked = useCallback(() => {
    if (modeRef.current !== "ambient" || !ambientBlockedRef.current) return;
    tapToPlay();
  }, [tapToPlay]);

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

    // A feed track put back after ambient: restore where it was, and DO NOT
    // play. Pressing play is what loaded this, and that call is already in
    // flight; nothing here may start playback on its own.
    if (restoreAtRef.current > 0) {
      const restoreAt = restoreAtRef.current;
      restoreAtRef.current = 0;

      try {
        audio.currentTime = restoreAt;
        setPosition(restoreAt);
      } catch {
        // Not seekable yet; starting from the top is an acceptable fallback.
      }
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

    // Playing again clears every ambient problem state: the browser accepted
    // the play, so it is not blocked, and a track loaded, so it is not failing.
    ambientBlockedRef.current = false;
    ambientStalledRef.current = false;
    ambientFailuresRef.current = 0;
    setAmbientBlocked(false);
    setAmbientStalled(false);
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
      const key = recordKey(modeRef.current, id);

      // A handed-over track reaching its end counts only if it had actually
      // been played for the threshold as a feed play. Without this, the end of
      // a track would be an accidental way to turn ambient listening into a
      // deliberate play.
      const handedOverAndShort =
        handoffTrackRef.current === id &&
        accumulatedRef.current < PLAY_COUNT_AFTER_SECONDS;

      if (!handedOverAndShort && !recordedRef.current.has(key)) {
        if (modeRef.current === "ambient") void recordAmbientPlay(id);
        else void recordPlay(id);
      }

      // A finished track is forgotten, so playing it again later in the same
      // session is reported again instead of being suppressed by the memory of
      // the first play.
      recordedRef.current.delete(key);

      // The handoff exemption was for that one run of the track.
      if (handoffTrackRef.current === id) handoffTrackRef.current = null;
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

    // The one exception is ambient music, which never ends on its own: the end
    // of the queue is where the next shuffle starts.
    if (nextAt === -1 && modeRef.current === "ambient") {
      void continueAmbient();
      return;
    }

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
  }, [start, continueAmbient]);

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

    // Ambient music skips a track it cannot load rather than stopping on it:
    // a band that went quiet over one broken file would be the silent stop
    // this feature promises not to have. Three failures in a row means the
    // problem is bigger than one track, and then it says so.
    if (modeRef.current === "ambient") {
      ambientFailuresRef.current += 1;
      setPlaying(false);

      if (ambientFailuresRef.current >= MAX_AMBIENT_FAILURES) {
        ambientStalledRef.current = true;
        setAmbientStalled(true);
        return;
      }

      const nextAt = nextIndexWithoutWrap(
        queueRef.current,
        currentIdRef.current,
      );

      if (nextAt === -1) void continueAmbient();
      else start(queueRef.current[nextAt].id);

      return;
    }

    setUnavailable(true);
    setPlaying(false);
  }, [start, continueAmbient]);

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

      // The key carries the source, so an ambient report is remembered apart
      // from a feed one: the database dedupes them separately, and a shared
      // memory here would quietly skip a report it would have accepted.
      const key = recordKey(modeRef.current, trackId);

      if (
        accumulatedRef.current >= PLAY_COUNT_AFTER_SECONDS &&
        !recordedRef.current.has(key)
      ) {
        recordedRef.current.set(key, Date.now());

        if (modeRef.current === "ambient") void recordAmbientPlay(trackId);
        else void recordPlay(trackId);
      }
    }, 1000);

    return () => window.clearInterval(timer);
  }, [playing, currentId, counterEpoch]);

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
    // rather than letting the database refuse it. getSession() reads the
    // session from the browser's own storage: no round trip, where getUser()
    // asked Supabase Auth on every shell mount. Safe here because the id only
    // decides whether a button is drawn; the database refuses a self-follow
    // whatever this says.
    void (async () => {
      const supabase = createClient();
      const {
        data: { session },
      } = await supabase.auth.getSession();
      if (!cancelled) setUserId(session?.user?.id ?? null);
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
  // A block, as far as the player is concerned (0029)
  // -------------------------------------------------------------------------
  const forgetArtist = useCallback(
    (artistId: string) => {
      const theirs = (track: PlayerTrack) => track.artist_id === artistId;

      if (followedIdsRef.current.has(artistId)) {
        const next = new Set(followedIdsRef.current);
        next.delete(artistId);
        followedIdsRef.current = next;
        setFollowedIdsState(next);
      }

      const before = queueRef.current;
      const playingTheirs = currentSnapshotRef.current?.artist_id === artistId;
      const inBand = modeRef.current === "ambient";

      // Where the band goes next if one of THEIR tracks is playing in it: the
      // first track after it, in the order it was going to play, that is not
      // theirs. Worked out BEFORE the queue is pruned, because afterwards the
      // playing track is no longer in it to find a position from.
      let successor: PlayerTrack | null = null;
      if (playingTheirs && inBand) {
        const at = before.findIndex((track) => track.id === currentIdRef.current);
        successor =
          at === -1
            ? null
            : (before.slice(at + 1).find((track) => !theirs(track)) ?? null);
      }

      const kept = before.filter((track) => !theirs(track));

      if (kept.length !== before.length) {
        queueSignatureRef.current = kept.map((track) => track.id).join(",");
        queueRef.current = kept;
        setQueueState(kept);
      }

      // The band keeps two more copies of tracks that have not played yet: the
      // next shuffle, fetched early, and the feed queue it will put back when
      // the member leaves. Both are cleaned, or a blocked artist's track would
      // arrive with the next reshuffle or the next return to the feed.
      if (prefetchedRef.current) {
        const fresh = prefetchedRef.current.filter((track) => !theirs(track));
        prefetchedRef.current = fresh.length > 0 ? fresh : null;
      }

      const saved = savedFeedRef.current;
      if (saved) {
        savedFeedRef.current = {
          ...saved,
          queue: saved.queue.filter((track) => !theirs(track)),
          current: saved.current && theirs(saved.current) ? null : saved.current,
        };
      }

      if (!playingTheirs) return;

      if (inBand) {
        // Skipped, not stopped: a band that fell silent because somebody was
        // blocked is the silent stop it promises never to be. Silence NOW, then
        // the next track, or a fresh shuffle if nothing is left to play.
        audioRef.current?.pause();

        if (successor) start(successor.id);
        else void continueAmbient();

        return;
      }

      // Stopping goes through the same door a cleared player always uses: with
      // no current id the source effect empties the element and clears
      // `current`, so the mini-player goes with it.
      audioRef.current?.pause();
      loadedIdRef.current = null;
      currentIdRef.current = null;
      currentSnapshotRef.current = null;
      hasPlayedRef.current = false;
      accumulatedRef.current = 0;
      setCurrentId(null);
    },
    [continueAmbient, start],
  );

  // -------------------------------------------------------------------------
  // Keep the id ref in step with state, for handlers created before a render.
  // -------------------------------------------------------------------------
  useEffect(() => {
    currentIdRef.current = currentId;
  }, [currentId]);

  const ambient = useMemo<AmbientControls>(
    () => ({
      active: ambientActive,
      blocked: ambientBlocked,
      stalled: ambientStalled,
      enter: enterAmbient,
      exit: exitAmbient,
      handoff: handoffAmbient,
      tapToPlay,
      resumeIfBlocked,
    }),
    [
      ambientActive,
      ambientBlocked,
      ambientStalled,
      enterAmbient,
      exitAmbient,
      handoffAmbient,
      tapToPlay,
      resumeIfBlocked,
    ],
  );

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
      ambient,
      setQueue,
      play,
      toggle,
      next,
      previous,
      seek,
      toggleSaved,
      toggleFollow,
      forgetArtist,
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
      ambient,
      setQueue,
      play,
      toggle,
      next,
      previous,
      seek,
      toggleSaved,
      toggleFollow,
      forgetArtist,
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
