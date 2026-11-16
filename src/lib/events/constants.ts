/**
 * The retention events (0031), as the browser sends them.
 *
 * This is the closed set. log_app_event() accepts exactly these three names, and
 * handle_tapped takes exactly these two platforms; anything else is 22023 in the
 * database, so widening a list here without a migration only moves the failure
 * to a call that is swallowed (docs/SECURITY.md, closed lists).
 *
 * Nothing here can carry another person's id, and that is on purpose: an event
 * says that THIS member did something, never to whom. A handle tap records the
 * platform and nothing about whose handle it was.
 */

export const HANDLE_PLATFORMS = ["whatsapp", "instagram"] as const;

export type HandlePlatform = (typeof HANDLE_PLATFORMS)[number];

export type AppEvent =
  | { name: "active_day" }
  | { name: "matches_opened" }
  | { name: "handle_tapped"; platform: HandlePlatform };

/**
 * Today's date in Ile-Ife, as YYYY-MM-DD.
 *
 * The database decides what "a day" is (event_day is the Africa/Lagos date), so
 * the client only needs to know when that date has changed since it last
 * reported, to report again. en-CA happens to format as year-month-day, which is
 * why it is used: the string is compared, never parsed.
 */
export function lagosDay(now: Date = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Lagos",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}
