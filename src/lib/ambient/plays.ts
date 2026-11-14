"use client";

import { createClient } from "@/lib/supabase/client";

/**
 * The two writes the ambient band makes, both from the browser.
 *
 * Both swallow every failure on purpose, for the reason recordPlay() does: a
 * play or a tap that was not counted leaves a metric one short, while one that
 * throws is a broken player.
 */

/**
 * One ambient play, reported on the same 30 second rule as a feed play and
 * deduped for 30 minutes within source = 'ambient' (record_ambient_play(),
 * 0028). It never reaches the artist's studio count, the chart or a link's
 * "active" number.
 */
export async function recordAmbientPlay(trackId: string): Promise<void> {
  try {
    const supabase = createClient();
    await supabase.rpc("record_ambient_play", { p_track_id: trackId });
  } catch {
    // Deliberately ignored — see the note above.
  }
}

/**
 * One tap on the artist name in the band: at most one per member, per track,
 * per Lagos day (log_ambient_tap(), 0028). The tap rate that gates any paid
 * placement is taps over ambient plays.
 *
 * FIRE AND FORGET, and the caller must NOT await it. It is a plain browser
 * request rather than a server action precisely so it cannot join Next's
 * action queue: navigation to the artist page proceeds at once, and a client
 * navigation does not cancel a request that is already on the wire.
 */
export function logAmbientTap(trackId: string): void {
  try {
    const supabase = createClient();

    void Promise.resolve(
      supabase.rpc("log_ambient_tap", { p_track_id: trackId }),
    ).catch(() => {
      // Deliberately ignored: nobody is waiting for this.
    });
  } catch {
    // Deliberately ignored: nobody is waiting for this.
  }
}
