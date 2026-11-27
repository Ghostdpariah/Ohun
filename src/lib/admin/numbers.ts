import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import type { DbError } from "@/lib/artists/applications";
import type { BetaNumbers } from "@/lib/admin/numbers-constants";

/**
 * beta_numbers() (0038): one row of totals for a range of Lagos days.
 *
 * The function is SECURITY DEFINER and raises manager_only (P0026) itself; the page
 * gate decides what to render and the database decides everything else. It returns
 * counts, rates and a median, and nothing that names a person.
 *
 * "The call failed" is never an empty row. Two failures are told apart because the
 * page says different things for them:
 *
 *   not_applied   0038 has not been applied to this database yet (PostgREST says
 *                 PGRST202, Postgres 42883): the page says so in plain words
 *   error         anything else: the database's own code and message, shown in
 *                 development only
 */
export type NumbersResult =
  | { status: "ok"; data: BetaNumbers }
  | { status: "not_applied" }
  | { status: "error"; error: DbError };

// PGRST202: PostgREST cannot find the function in its schema cache. 42883: Postgres.
const NOT_APPLIED_CODES = new Set(["PGRST202", "42883"]);

/** bigint and numeric come back as JSON numbers; coerce defensively all the same. */
function asNumber(value: unknown): number | null {
  if (value === null || value === undefined) return null;

  const n = Number(value);

  return Number.isFinite(n) ? n : null;
}

const NULLABLE = new Set([
  "ambient_tap_rate",
  "oau_verified_pct",
  "median_hours_to_first_action",
]);

const FIELDS: Array<keyof BetaNumbers> = [
  "joins",
  "activated",
  "day1_eligible",
  "day1_return",
  "day7_eligible",
  "day7_return",
  "members_active_in_range",
  "matches_opened",
  "says_hi",
  "passes",
  "mutual_matches",
  "handle_taps_whatsapp",
  "handle_taps_instagram",
  "mutuals_with_a_handle_tap",
  "feed_plays",
  "ambient_plays",
  "ambient_taps",
  "ambient_tap_rate",
  "members_total",
  "oau_verified",
  "oau_verified_pct",
  "artist_applications",
  "artists_approved",
  "tracks_published",
  "reports_filed",
  "reports_closed",
  "median_hours_to_first_action",
];

export async function getBetaNumbers(
  from: string,
  to: string,
): Promise<NumbersResult> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("beta_numbers", {
    p_from: from,
    p_to: to,
  });

  if (error) {
    if (error.code && NOT_APPLIED_CODES.has(error.code)) {
      return { status: "not_applied" };
    }

    logServerError("admin:beta_numbers", error);

    return {
      status: "error",
      error: {
        code: error.code ?? "unknown",
        message: error.message ?? "no message",
      },
    };
  }

  const row = Array.isArray(data) ? (data[0] as Record<string, unknown> | undefined) : undefined;

  if (!row) {
    logServerError("admin:beta_numbers", {
      code: "empty",
      message: "beta_numbers returned no row",
    });

    return {
      status: "error",
      error: { code: "empty", message: "beta_numbers returned no row" },
    };
  }

  // Every field is read by name, so a column missing from the answer is a visible
  // fault and not a silent zero.
  const out: Partial<Record<keyof BetaNumbers, number | null>> = {};

  for (const field of FIELDS) {
    const value = asNumber(row[field]);

    if (value === null && !NULLABLE.has(field)) {
      logServerError("admin:beta_numbers", {
        code: "shape",
        message: `beta_numbers returned no value for ${field}`,
      });

      return {
        status: "error",
        error: { code: "shape", message: `no value for ${field}` },
      };
    }

    out[field] = value;
  }

  return { status: "ok", data: out as BetaNumbers };
}
