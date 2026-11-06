"use client";

import { createClient } from "@/lib/supabase/client";

/**
 * Reports one play.
 *
 * Called by the player after PLAY_COUNT_AFTER_SECONDS of playback, or when the
 * track ends, whichever comes first. record_play() (0012) is the authority on
 * what counts: it silently ignores a repeat inside 30 minutes, so calling this
 * more often than necessary is harmless.
 *
 * Failures are swallowed on purpose. A play that was not counted is a metric
 * that is one short; a play that throws is a broken player. If the track was
 * taken down mid-playback, record_play() raises track_not_playable — that is
 * not a playback error and must not surface as one.
 */
export async function recordPlay(trackId: string): Promise<void> {
  try {
    const supabase = createClient();
    await supabase.rpc("record_play", { p_track_id: trackId });
  } catch {
    // Deliberately ignored — see the note above.
  }
}
