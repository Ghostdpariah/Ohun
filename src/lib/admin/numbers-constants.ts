import { OAU_EMAIL_DOMAIN } from "@/lib/verification/constants";

/**
 * /admin/numbers: the shapes, the date range and the words, with no server code in
 * them (so they can be read from anywhere and looked at without a database).
 *
 * The numbers themselves come from beta_numbers() (0038): ONE row of totals for a
 * range of Lagos days, admins and managers left out of every count, no ids and no
 * per-person rows. Nothing here can name a person because nothing the function
 * returns can.
 */

/** The longest range beta_numbers() accepts, in days between the two dates. */
export const NUMBERS_MAX_SPAN_DAYS = 730;

/** The page opens on today and the six days before it: seven Lagos days. */
export const NUMBERS_DEFAULT_DAYS = 7;

export const NUMBERS_PATH = "/admin/numbers";

/**
 * One row of beta_numbers(). The database returns every column as a number, or null
 * where a rate has nothing to divide by. The names are the function's.
 */
export type BetaNumbers = {
  joins: number;
  activated: number;
  day1_eligible: number;
  day1_return: number;
  day7_eligible: number;
  day7_return: number;
  members_active_in_range: number;
  matches_opened: number;
  says_hi: number;
  passes: number;
  mutual_matches: number;
  handle_taps_whatsapp: number;
  handle_taps_instagram: number;
  mutuals_with_a_handle_tap: number;
  feed_plays: number;
  ambient_plays: number;
  ambient_taps: number;
  ambient_tap_rate: number | null;
  members_total: number;
  oau_verified: number;
  oau_verified_pct: number | null;
  artist_applications: number;
  artists_approved: number;
  tracks_published: number;
  reports_filed: number;
  reports_closed: number;
  median_hours_to_first_action: number | null;
};

// ---------------------------------------------------------------------------
// The range
// ---------------------------------------------------------------------------

const DAY_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MS = 24 * 60 * 60 * 1000;

/** YYYY-MM-DD as a UTC midnight, or null when it is not a real calendar date. */
function dayToMs(day: string): number | null {
  if (!DAY_PATTERN.test(day)) return null;

  const ms = Date.parse(`${day}T00:00:00Z`);

  if (Number.isNaN(ms)) return null;

  // 2026-02-31 parses to March 3 in some engines; the round trip catches it.
  return new Date(ms).toISOString().slice(0, 10) === day ? ms : null;
}

function msToDay(ms: number): string {
  return new Date(ms).toISOString().slice(0, 10);
}

/** Today's date in Lagos, which is what the database means by a day. */
export function lagosToday(now: Date = new Date()): string {
  // en-CA formats as YYYY-MM-DD.
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Lagos",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

export function defaultRange(now: Date = new Date()): { from: string; to: string } {
  const to = lagosToday(now);
  const toMs = dayToMs(to) ?? Date.now();

  return { from: msToDay(toMs - (NUMBERS_DEFAULT_DAYS - 1) * DAY_MS), to };
}

export type ResolvedRange =
  | { ok: true; from: string; to: string }
  /** `from` and `to` are what to show in the form: what was typed if it was a date, else the default. */
  | { ok: false; from: string; to: string; reason: "dates" | "order" | "span" };

/**
 * The range from the URL. Missing or not a date falls back to the default; a pair
 * that is backwards or longer than the database accepts is refused here with a
 * reason, so the page can say so without a round trip (the database checks again).
 */
export function resolveRange(
  fromParam: string | undefined,
  toParam: string | undefined,
  now: Date = new Date(),
): ResolvedRange {
  const fallback = defaultRange(now);

  const hasFrom = typeof fromParam === "string" && fromParam !== "";
  const hasTo = typeof toParam === "string" && toParam !== "";

  if (!hasFrom && !hasTo) return { ok: true, ...fallback };

  const fromMs = hasFrom ? dayToMs(fromParam) : dayToMs(fallback.from);
  const toMs = hasTo ? dayToMs(toParam) : dayToMs(fallback.to);

  if (fromMs === null || toMs === null) {
    return {
      ok: false,
      from: fromMs === null ? fallback.from : msToDay(fromMs),
      to: toMs === null ? fallback.to : msToDay(toMs),
      reason: "dates",
    };
  }

  const from = msToDay(fromMs);
  const to = msToDay(toMs);

  if (fromMs > toMs) return { ok: false, from, to, reason: "order" };

  if ((toMs - fromMs) / DAY_MS > NUMBERS_MAX_SPAN_DAYS) {
    return { ok: false, from, to, reason: "span" };
  }

  return { ok: true, from, to };
}

export const RANGE_PROBLEMS = {
  dates: "Pick two dates, start and end.",
  order: "The start date must not be after the end date.",
  span: "Pick a range of two years or less.",
} as const;

// ---------------------------------------------------------------------------
// The table
// ---------------------------------------------------------------------------

export type NumbersRow = {
  key: string;
  metric: string;
  value: string;
  definition: string;
};

const NO_VALUE = "–";

const integer = new Intl.NumberFormat("en-GB");

function whole(value: number): string {
  return integer.format(value);
}

/** 40 not 40.0, 33.3 not 33.33. */
function percent(value: number): string {
  return `${Number(value.toFixed(1))}%`;
}

/** "2 of 4 (50%)", or just "0 of 0" when there is nothing to divide by. */
function share(part: number, total: number): string {
  if (total <= 0) return `${whole(part)} of ${whole(total)}`;

  return `${whole(part)} of ${whole(total)} (${percent((100 * part) / total)})`;
}

/**
 * The page's table, in the order the metrics are asked for. A null from the
 * database (a rate with no denominator, a median with nothing closed) is a dash,
 * never a zero: "no ambient plays" and "nobody tapped" are different answers.
 */
export function numbersRows(n: BetaNumbers): NumbersRow[] {
  return [
    {
      key: "joins",
      metric: "Joins",
      value: whole(n.joins),
      definition: "Members who joined on these days. Admins and managers are never counted.",
    },
    {
      key: "activated",
      metric: "Activated",
      value: share(n.activated, n.joins),
      definition:
        "Of those joins: picked a name and at least one reason for being here, and played a feed track within 24 hours of joining.",
    },
    {
      key: "day1_return",
      metric: "Came back on day 1",
      value: share(n.day1_return, n.day1_eligible),
      definition:
        "Of the joins whose day 1 has passed: active on the day after joining (Lagos days). That day can fall after the end of the range.",
    },
    {
      key: "day7_return",
      metric: "Came back on day 7",
      value: share(n.day7_return, n.day7_eligible),
      definition:
        "Of the joins whose day 7 has passed: active on the seventh day after joining.",
    },
    {
      key: "active",
      metric: "Active members",
      value: whole(n.members_active_in_range),
      definition: "Members who were active on at least one day in the range.",
    },
    {
      key: "matches_opened",
      metric: "Opened Matches",
      value: whole(n.matches_opened),
      definition: "Members who opened Matches at least once in the range.",
    },
    {
      key: "says_hi",
      metric: "Said hi",
      value: whole(n.says_hi),
      definition: "Hi decisions made by members in the range.",
    },
    {
      key: "passes",
      metric: "Passed",
      value: whole(n.passes),
      definition: "Pass decisions made by members in the range.",
    },
    {
      key: "mutual",
      metric: "Mutual matches",
      value: whole(n.mutual_matches),
      definition:
        "Pairs who both said hi, counted once, on the day the second hi was said.",
    },
    {
      key: "tap_whatsapp",
      metric: "WhatsApp taps",
      value: whole(n.handle_taps_whatsapp),
      definition:
        "Times a member tapped a WhatsApp handle on a match, at most once per member per day. Whose handle is never recorded.",
    },
    {
      key: "tap_instagram",
      metric: "Instagram taps",
      value: whole(n.handle_taps_instagram),
      definition:
        "Times a member tapped an Instagram handle on a match, at most once per member per day.",
    },
    {
      key: "mutual_tap",
      metric: "Mutual matches with a handle tap",
      value: whole(n.mutuals_with_a_handle_tap),
      definition:
        "Mutual matches where either person tapped a handle on or after the day they matched. Approximate: a tap is not tied to that match.",
    },
    {
      key: "feed_plays",
      metric: "Feed plays",
      value: whole(n.feed_plays),
      definition:
        "Plays of a track from the feed, at most one per member per track every 30 minutes.",
    },
    {
      key: "ambient_plays",
      metric: "Ambient plays",
      value: whole(n.ambient_plays),
      definition: "Plays from the ambient music band.",
    },
    {
      key: "ambient_taps",
      metric: "Ambient taps",
      value: whole(n.ambient_taps),
      definition:
        "Times a member opened an artist from the ambient band, at most once per member per track per day.",
    },
    {
      key: "ambient_rate",
      metric: "Ambient tap rate",
      value:
        n.ambient_tap_rate === null ? NO_VALUE : percent(100 * n.ambient_tap_rate),
      definition:
        "Ambient taps divided by ambient plays. A dash when there were no ambient plays.",
    },
    {
      key: "oau_verified",
      metric: "OAU verified",
      value:
        n.oau_verified_pct === null
          ? `${whole(n.oau_verified)} of ${whole(n.members_total)}`
          : `${whole(n.oau_verified)} of ${whole(n.members_total)} (${percent(n.oau_verified_pct)})`,
      definition: `Members, as at the end of the range, who entered a code sent to an ${OAU_EMAIL_DOMAIN} address. It shows they can read that inbox. It doesn’t confirm identity or age.`,
    },
    {
      key: "applications",
      metric: "Artist applications",
      value: whole(n.artist_applications),
      definition: "Requests to become an artist, filed in the range.",
    },
    {
      key: "approved",
      metric: "Artists approved",
      value: whole(n.artists_approved),
      definition: "Artist applications approved in the range, whenever they were filed.",
    },
    {
      key: "tracks",
      metric: "Tracks published",
      value: whole(n.tracks_published),
      definition:
        "Tracks published in the range, including any removed or taken down since.",
    },
    {
      key: "reports_filed",
      metric: "Reports filed",
      value: whole(n.reports_filed),
      definition:
        "Reports of a person or a track filed in the range, closed or not. Reports from admins and managers are not counted.",
    },
    {
      key: "reports_closed",
      metric: "Reports closed",
      value: whole(n.reports_closed),
      definition: "Of those, how many have been actioned or dismissed.",
    },
    {
      key: "median_hours",
      metric: "Median hours to close a report",
      value:
        n.median_hours_to_first_action === null
          ? NO_VALUE
          : `${Number(n.median_hours_to_first_action.toFixed(1))} h`,
      definition:
        "The middle time from a report being filed to a manager closing it, for the closed ones. A dash when none are closed.",
    },
  ];
}
