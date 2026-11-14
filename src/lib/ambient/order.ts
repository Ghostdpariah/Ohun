import type { PlayerTrack } from "@/components/player/queue";

/**
 * Makes a refilled queue differ from the one that just ran out, and keeps the
 * join between the two from repeating an artist.
 *
 * ambient_queue() hands back a fresh shuffle, but a shuffle can land on the
 * same order, and a small catalogue makes that likely: with two tracks it is
 * one chance in two. "Never loop the same order" is a promise about what the
 * member hears, so it is enforced here rather than hoped for.
 *
 *   * The same sequence as before is REVERSED. Reversing keeps every pair of
 *     neighbours, so the database's "never the same artist twice in a row"
 *     still holds inside the queue.
 *   * A first track that is the very track that just played is moved to the
 *     end, so the music never restarts on the song it just finished.
 *   * THE SEAM: the database cannot know what was playing when it shuffled, so
 *     the first track of the new queue can be by the artist who just played.
 *     When it is, the first two tracks swap.
 *
 * What it cannot fix, and does not claim to:
 *   * a catalogue of one track, which can only repeat;
 *   * a second track by that same artist, where swapping changes nothing;
 *   * the swap putting the old first track next to a third by the same artist.
 *     It is a repair at the seam, not a re-check of the whole queue, and a
 *     repeat that survives it is better than the music stopping.
 */
export function freshOrder(
  previousIds: readonly string[],
  lastPlayed: { id: string; artistId: string | null } | null,
  fresh: readonly PlayerTrack[],
): PlayerTrack[] {
  if (fresh.length < 2) return [...fresh];

  let order = [...fresh];

  if (order.map((track) => track.id).join(",") === previousIds.join(",")) {
    order = order.reverse();
  }

  if (lastPlayed && order[0].id === lastPlayed.id) {
    order = [...order.slice(1), order[0]];
  }

  if (
    lastPlayed &&
    lastPlayed.artistId !== null &&
    order[0].artist_id === lastPlayed.artistId
  ) {
    order = [order[1], order[0], ...order.slice(2)];
  }

  return order;
}
