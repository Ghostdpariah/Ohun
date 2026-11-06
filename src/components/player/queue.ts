/**
 * Queue arithmetic, kept out of the provider so it can be read and reasoned
 * about without React in the way.
 *
 * The queue is whatever the feed is showing: the published tracks in feed
 * order, already narrowed by the genre filter. "Next" therefore means "the next
 * row on screen", which is the only definition that matches what a person
 * sees.
 */

export type PlayerTrack = {
  id: string;
  title: string;
  artist_name: string;
  artist_id: string;
  genre: string;
  /** 192 px thumbnail — mini-player, feed rows. */
  cover_url: string | null;
  /** 1024 px cover — Now Playing, Media Session artwork. */
  cover_full_url: string | null;
  /** ISO timestamp, used for the "New this week" label. */
  created_at: string;
};

/** -1 when the id is not in the queue (filter changed under a playing track). */
export function indexOfTrack(
  queue: readonly PlayerTrack[],
  trackId: string | null,
): number {
  if (!trackId) return -1;
  return queue.findIndex((track) => track.id === trackId);
}

/**
 * The next position, wrapping at the end.
 *
 * Wrapping means the feed never falls silent on its own: the last track
 * advances to the first. A track that is no longer in the queue (the filter
 * changed) starts again from the top, which is the least surprising answer —
 * "next" from nowhere is the beginning.
 */
export function nextIndex(
  queue: readonly PlayerTrack[],
  currentId: string | null,
): number {
  if (queue.length === 0) return -1;

  const current = indexOfTrack(queue, currentId);
  if (current === -1) return 0;

  return (current + 1) % queue.length;
}

/** The previous position, wrapping at the start. */
export function previousIndex(
  queue: readonly PlayerTrack[],
  currentId: string | null,
): number {
  if (queue.length === 0) return -1;

  const current = indexOfTrack(queue, currentId);
  if (current === -1) return 0;

  return (current - 1 + queue.length) % queue.length;
}

/**
 * The next position WITHOUT wrapping, or -1 when there is nothing after the
 * current track.
 *
 * Used for auto-advance when a track ends. The queue should stop at its end
 * rather than loop: a one-track queue that wrapped would replay itself forever,
 * and a listener who walked away would come back to the same song still going.
 * The manual Next button keeps using nextIndex(), which does wrap — a person
 * pressing a button asked for something to happen.
 *
 * Returns -1 when the current track is not in the queue at all (the filter
 * changed under it). There is no "after" a track that is not in the list.
 */
export function nextIndexWithoutWrap(
  queue: readonly PlayerTrack[],
  currentId: string | null,
): number {
  const current = indexOfTrack(queue, currentId);
  if (current === -1) return -1;
  if (current + 1 >= queue.length) return -1;
  return current + 1;
}

/** Seconds to m:ss. Negative, NaN and Infinity all read as 0:00. */
export function formatTime(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 0) return "0:00";

  const whole = Math.floor(seconds);
  const minutes = Math.floor(whole / 60);
  const rest = whole % 60;

  return `${minutes}:${rest.toString().padStart(2, "0")}`;
}

/** True when the track was published within the last seven days. */
export function isNewThisWeek(createdAt: string): boolean {
  const published = new Date(createdAt).getTime();
  if (!Number.isFinite(published)) return false;

  const sevenDays = 7 * 24 * 60 * 60 * 1000;
  return Date.now() - published < sevenDays;
}
