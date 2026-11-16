"use client";

import { useEffect, useRef } from "react";
import { logAppEvent } from "@/lib/events/client";
import { lagosDay } from "@/lib/events/constants";

/**
 * Reports "the member is here" once per Lagos day, without ever being noticed.
 *
 * Renders nothing. It exists so a server component, a page or the shell layout,
 * can ask for an event without becoming a client component.
 *
 * Two things make "once per day" honest on a phone:
 *
 *   * It waits for the page to be VISIBLE. A tab that loads in the background
 *     has not been opened by anybody.
 *   * It reports again when the Lagos date has changed since it last did, on the
 *     next time the page becomes visible. Phone browsers keep tabs for days, so
 *     a member who comes back to the tab they left open has been active today
 *     without a reload, and a mount-only report would never see them.
 *
 * Which events: active_day (the shell, so the whole signed-in app) and
 * matches_opened (the Matches page). A handle tap is not here, because it is a
 * click and not a mount: see HandleLink.
 *
 * The database keeps one row a day whatever happens here (0031), so this is
 * only about not making pointless calls. A failed call clears the remembered day
 * so the next visibility change tries again.
 */
export function LogEventOnMount({
  name,
}: {
  name: "active_day" | "matches_opened";
}) {
  const lastReportedDay = useRef<string | null>(null);

  useEffect(() => {
    function report() {
      if (document.visibilityState !== "visible") return;

      const today = lagosDay();
      if (lastReportedDay.current === today) return;

      lastReportedDay.current = today;

      void logAppEvent({ name }).then((accepted) => {
        if (!accepted) lastReportedDay.current = null;
      });
    }

    report();
    document.addEventListener("visibilitychange", report);

    return () => document.removeEventListener("visibilitychange", report);
  }, [name]);

  return null;
}
