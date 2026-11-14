"use client";

import { createClient } from "@/lib/supabase/client";
import type { DecideResult } from "@/lib/matches/types";

/**
 * Says hi, or passes, once and for ever.
 *
 * decide_match() (0027) is the whole rule: the offer has to be the caller's
 * (P0047), a decision cannot be repeated or changed (P0048), and a pass tells
 * nobody. It is called from the browser with the member's own session, like
 * record_play(), because the answer is small and a server action would queue
 * behind whatever else the screen is fetching.
 *
 * P0047 and P0048 are the same outcome here, "gone", because the screen does
 * the same thing for both: quietly move on to the next card. A double tap
 * lands on P0048 and nobody needs to hear about it.
 *
 * The handles come back ONLY when this decision made the pair mutual, which is
 * decided in the database, not here.
 */
export async function decideMatch(
  offerId: string,
  decision: "pass" | "hi",
): Promise<DecideResult> {
  try {
    const supabase = createClient();
    const { data, error } = await supabase.rpc("decide_match", {
      p_offer_id: offerId,
      p_decision: decision,
    });

    if (error) {
      if (
        error.code === "P0047" ||
        error.code === "P0048" ||
        error.message === "offer_not_found" ||
        error.message === "already_decided"
      ) {
        return { status: "gone" };
      }

      return { status: "error" };
    }

    const row = (Array.isArray(data) ? data[0] : data) as
      | { mutual: boolean; whatsapp: string | null; instagram: string | null }
      | undefined;

    if (!row) return { status: "error" };

    return {
      status: "ok",
      mutual: row.mutual === true,
      whatsapp: row.whatsapp ?? null,
      instagram: row.instagram ?? null,
    };
  } catch {
    return { status: "error" };
  }
}
