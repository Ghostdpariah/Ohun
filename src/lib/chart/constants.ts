/**
 * The chart, as the screen needs it (0031). Pure values and functions with no
 * server imports, so the client row can use them too.
 *
 * What weekly_chart() returns is a rank, a track id, the rank the track had the
 * week before (null when it was not on that chart) and whether it is new. It
 * returns no count and no person. This file turns the last two into the little
 * badge the design draws.
 */

export type ChartMovement =
  | { kind: "up"; places: number }
  | { kind: "down"; places: number }
  | { kind: "same" }
  | { kind: "new" }
  /** No chart the week before to compare with: nothing is drawn. */
  | { kind: "none" };

/**
 * previous_rank - rank is how many places a track climbed, so a positive number
 * is up. A track with no previous rank is "new" only when is_new says the week
 * before HAD a chart; otherwise there is nothing to move against, which is the
 * first chart, and it carries no badges at all.
 */
export function movementOf(
  rank: number,
  previousRank: number | null,
  isNew: boolean,
): ChartMovement {
  if (previousRank === null) return isNew ? { kind: "new" } : { kind: "none" };

  const climbed = previousRank - rank;

  if (climbed > 0) return { kind: "up", places: climbed };
  if (climbed < 0) return { kind: "down", places: -climbed };

  return { kind: "same" };
}

/** Spoken, for the badge that is only an arrow and a number. */
export function movementLabel(movement: ChartMovement): string | null {
  switch (movement.kind) {
    case "up":
      return `Up ${movement.places} ${movement.places === 1 ? "place" : "places"} since last week`;
    case "down":
      return `Down ${movement.places} ${movement.places === 1 ? "place" : "places"} since last week`;
    case "same":
      return "No change since last week";
    case "new":
      return "New on the chart";
    case "none":
      return null;
  }
}

const MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
] as const;

function parts(isoDate: string): { day: number; month: string } | null {
  const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(isoDate);
  if (!match) return null;

  const month = MONTHS[Number(match[2]) - 1];
  if (!month) return null;

  return { day: Number(match[3]), month };
}

/**
 * "3 to 9 Nov", or "30 Nov to 6 Dec" across a month. chart_week() returns two
 * calendar dates, Monday and Sunday, already in Lagos time, so they are read as
 * plain dates and never through a timezone. Null when either is not a date, and
 * the screen then simply omits the range.
 */
export function weekRangeLabel(start: string, end: string): string | null {
  const from = parts(start);
  const to = parts(end);

  if (!from || !to) return null;

  return from.month === to.month
    ? `${from.day} to ${to.day} ${to.month}`
    : `${from.day} ${from.month} to ${to.day} ${to.month}`;
}

/** What one chart row needs on screen. The cover is already a public URL. */
export type ChartRowView = {
  rank: number;
  id: string;
  artist_id: string;
  title: string;
  artist_name: string;
  cover_url: string | null;
  movement: ChartMovement;
};
