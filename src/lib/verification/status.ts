import "server-only";

import { cache } from "react";
import { logServerError } from "@/lib/log";
import { createClient } from "@/lib/supabase/server";

/**
 * The caller's own verification state, from my_oau_status() (0037).
 *
 * "unavailable" covers every way the answer can be missing, including a database that has
 * not had 0037 applied yet: the screens then draw nothing about verification rather than
 * an error, so the app keeps working before and after the migration. A missing function
 * is expected and is not logged.
 *
 * Cached for one request, so a page and its banner ask once.
 */

export type OauStatus =
  | {
      status: "ok";
      verified: boolean;
      verifiedAt: string | null;
      pending: boolean;
      /** The masked address ("t•••@student.oauife.edu.ng"), only while a code is pending. */
      emailHint: string | null;
      expiresAt: string | null;
      /** When a new code may be asked for. */
      resendAt: string | null;
      attemptsLeft: number | null;
    }
  | { status: "unavailable" };

type Row = {
  verified: boolean;
  verified_at: string | null;
  pending: boolean;
  email_hint: string | null;
  code_expires_at: string | null;
  resend_at: string | null;
  attempts_left: number | null;
};

export const getMyOauStatus = cache(async (): Promise<OauStatus> => {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_oau_status");

  if (error) {
    // PGRST202: the function is not in the schema cache (0037 not applied yet).
    if (error.code !== "PGRST202" && error.code !== "42883") {
      logServerError("verify:my_oau_status", error);
    }

    return { status: "unavailable" };
  }

  const row = ((Array.isArray(data) ? data[0] : data) ?? null) as Row | null;

  if (!row) return { status: "unavailable" };

  return {
    status: "ok",
    verified: row.verified === true,
    verifiedAt: row.verified_at,
    pending: row.pending === true,
    emailHint: row.email_hint,
    expiresAt: row.code_expires_at,
    resendAt: row.resend_at,
    attemptsLeft: row.attempts_left,
  };
});
