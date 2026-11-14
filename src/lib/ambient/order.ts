import type { PlayerTrack } from "@/components/player/queue";

/**
 * Makes a refilled queue differ from the one that just ran out.
 *
 * ambient_queue() hands back a fresh shuffle, but a shuffle can land on the
 * same order, and a small catalogue makes that likely: with two tracks it is
 * one chance in two. "Never loop the same order" is a promise about what the
 * member hears, so it is enforced here rather than hoped for.
 *
 *   * The same sequence as before is REVERSED. Reversing keeps every pair of
 *     neighbours, so the database's "never the same artist twice in a row"
 *     still holds inside the queue.
 *   * A first track that is the one that just played is moved to the end, so
 *     the music never restarts on the song it just finished.
 *
 * What it cannot fix: a catalogue of one track, which can only repeat, and a
 * first track by the same ARTIST as the last one played, which the database
 * cannot know about either. Both are rare and both are better than silence.
 */
export function freshOrder(
  previousIds: readonly string[],
  lastPlayedId: string | null,
  fresh: readonly PlayerTrack[],
): PlayerTrack[] {
  if (fresh.length < 2) return [...fresh];

  let order = [...fresh];

  if (order.map((track) => track.id).join(",") === previousIds.join(",")) {
    order = order.reverse();
  }

  if (order[0].id === lastPlayedId) {
    order = [...order.slice(1), order[0]];
  }

  return order;
}
