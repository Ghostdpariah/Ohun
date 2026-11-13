import "server-only";

import { cache } from "react";
import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import {
  isApplicationStatus,
  type ApplicationStatus,
} from "@/lib/artists/constants";

/**
 * The two reads behind /become-artist and the role-dependent Settings rows.
 *
 * artist_applications has no client grants at all (0024), so there is no
 * select to write here and no policy to lean on: my_artist_application() and
 * my_roles() are the only doors, and both are scoped to auth.uid() with no
 * argument that could point them somewhere else.
 *
 * The same rule as the referral queries: "the call failed" and "the answer is
 * no" are never collapsed. A failed RPC returns status:"error" and never
 * degrades to "you have not applied", because an application that silently
 * reads as absent is one somebody files twice.
 */

export type DbError = { code: string; message: string };

export type Result<T> =
  | { status: "ok"; data: T }
  | { status: "error"; error: DbError };

/**
 * The caller's latest application, or null when they have never applied.
 *
 * The row id is deliberately dropped. Nothing on this screen acts on a
 * specific application — the person has at most one that matters and the
 * function already knows which — so there is no reason to ship an identifier
 * to a browser.
 */
export type MyApplication = {
  artistName: string;
  status: ApplicationStatus;
  /** When it was filed. The pending screen says how long ago that was. */
  createdAt: string;
  decidedAt: string | null;
};

export type MyRoles = {
  isArtist: boolean;
  /** True for an admin as well, because public.is_manager() is (0018). */
  isManager: boolean;
  isAdmin: boolean;
  /** The latest application's status, or null when there has never been one. */
  applicationStatus: ApplicationStatus | null;
};

type ApplicationRow = {
  artist_name: string;
  status: string;
  created_at: string;
  decided_at: string | null;
};

type RolesRow = {
  is_artist: boolean;
  is_manager: boolean;
  is_admin: boolean;
  application_status: string | null;
};

function toDbError(error: {
  code?: string | null;
  message?: string | null;
}): DbError {
  return {
    code: error.code ?? "unknown",
    message: error.message ?? "no message",
  };
}

function fail(
  scope: string,
  error: { code?: string | null; message?: string | null },
): { status: "error"; error: DbError } {
  logServerError(`applications:${scope}`, error);
  return { status: "error", error: toDbError(error) };
}

export async function getMyApplication(): Promise<Result<MyApplication | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("my_artist_application");

  if (error) return fail("my_artist_application", error);

  // A set-returning function with no rows: never applied, which is a fact and
  // not a failure.
  const row = ((data ?? []) as ApplicationRow[])[0];
  if (!row) return { status: "ok", data: null };

  // The column is constrained, so an unrecognised status means the vocabulary
  // moved and this file did not. Treating it as a failure rather than guessing
  // is the only honest option: every branch of the screen depends on it.
  if (!isApplicationStatus(row.status)) {
    return fail("my_artist_application", {
      code: "unknown_status",
      message: `status not in the vocabulary: ${row.status}`,
    });
  }

  return {
    status: "ok",
    data: {
      artistName: row.artist_name,
      status: row.status,
      createdAt: row.created_at,
      decidedAt: row.decided_at,
    },
  };
}

export async function getMyRoles(): Promise<Result<MyRoles>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("my_roles");

  if (error) return fail("my_roles", error);

  const row = ((data ?? []) as RolesRow[])[0];

  // my_roles() always returns exactly one row for a signed-in caller. No row
  // means something other than "no roles" happened.
  if (!row) {
    return fail("my_roles", {
      code: "no_row",
      message: "my_roles returned no row",
    });
  }

  const status = row.application_status;

  return {
    status: "ok",
    data: {
      isArtist: row.is_artist === true,
      isManager: row.is_manager === true,
      isAdmin: row.is_admin === true,
      applicationStatus: isApplicationStatus(status) ? status : null,
    },
  };
}

/**
 * Request-scoped memoisation, same as cachedIsManager/cachedIsAdmin.
 *
 * Settings draws up to four role-dependent rows from this one answer. The
 * uncached form stays exported for Server Actions, which run outside a render
 * pass and should ask fresh rather than trust anything memoised.
 */
export const cachedMyRoles = cache(getMyRoles);
