"use client";

import { createClient } from "@/lib/supabase/client";
import type { AppEvent } from "@/lib/events/constants";

/**
 * Reports one retention event (log_app_event, 0031).
 *
 * FIRE AND FORGET, in the strict sense: callers do not await it and nothing is
 * ever shown, redirected or blocked because of it. It resolves to true when the
 * database accepted the call, false when it did not, and never rejects, so a
 * caller that wants to try again later can, and a caller that does not care
 * writes `void logAppEvent(...)`.
 *
 * The database is the authority on what counts: it keeps one row per event per
 * Lagos day (per platform for handle_tapped) and ignores a repeat in silence, so
 * calling this more than strictly necessary is harmless. It refuses a caller who
 * is not a member, and a suspended one, with P0031, and that is also fine: an
 * event that was not logged is a number that is one short, and a logging call
 * that throws would be a broken screen.
 *
 * The event is chosen from a closed set in TypeScript and again in the
 * function, and a handle tap carries a platform, never a person.
 */
export async function logAppEvent(event: AppEvent): Promise<boolean> {
  try {
    const supabase = createClient();

    const { error } = await supabase.rpc("log_app_event", {
      p_name: event.name,
      p_detail: event.name === "handle_tapped" ? event.platform : null,
    });

    return error === null;
  } catch {
    // Deliberately ignored: see the note above.
    return false;
  }
}
