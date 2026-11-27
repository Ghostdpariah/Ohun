import "server-only";

import type { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { pseudonymise } from "@/lib/rate-limit";
import { REPORT_LIMIT } from "@/lib/reports/constants";

/**
 * The per-member report allowance (0038, bucket "report").
 *
 * Keyed on an HMAC of the member's id, never the id: check_rate_limit() only ever
 * receives a digest. The key is namespaced ("report-member:") so the same member's
 * digest in another bucket is a different row, as oau_code's is.
 *
 * Development allows 1000 an hour so that testing the sheet does not lock the
 * developer out of it.
 *
 * ---- fails OPEN ----------------------------------------------------------------
 *
 * The sign-in and verification limits fail closed: a code that cannot be counted is
 * not sent. A report is the opposite. It is how a member asks for help with somebody
 * who is bothering them, and losing one to a broken counter is worse than the email
 * it might have cost. So when the counter cannot answer (0038 not applied yet, the
 * database slow, the pepper unset), this logs the database's own error and says
 * "unknown", and submitReport() files the report anyway. Only a clear "over" stops
 * one. The cost of failing open is that the limit does not hold while the counter is
 * down, which is the state the app was in before 0038.
 */

type ServerClient = Awaited<ReturnType<typeof createClient>>;

const LIMIT =
  process.env.NODE_ENV !== "production" ? 1000 : REPORT_LIMIT.limit;

/** "ok" (counted, under), "over" (counted, refused) or "unknown" (could not be counted). */
export async function reportAllowance(
  supabase: ServerClient,
  userId: string,
): Promise<"ok" | "over" | "unknown"> {
  try {
    const { data, error } = await supabase.rpc("check_rate_limit", {
      p_bucket: REPORT_LIMIT.bucket,
      p_key_hash: pseudonymise(`report-member:${userId}`),
      p_limit: LIMIT,
      p_window_seconds: REPORT_LIMIT.windowSeconds,
    });

    if (error) {
      // 22023: the bucket is not on the list, which is 0038 not applied yet.
      logServerError("reports:check_rate_limit", error);
      return "unknown";
    }

    return data === true ? "ok" : "over";
  } catch {
    // pseudonymise() throws when RATE_LIMIT_PEPPER is unset; the network can throw too.
    logServerError("reports:check_rate_limit", {
      code: "unreachable",
      message: "could not count the report",
    });
    return "unknown";
  }
}
