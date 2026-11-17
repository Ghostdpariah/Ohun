import "server-only";

import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";
import type {
  PendingApplication,
  TeamMember,
} from "@/lib/artists/constants";
import type { DbError, Result } from "@/lib/artists/applications";

/**
 * The manager and admin RPCs from 0024, in one place.
 *
 * Neither artist_applications nor the two role columns is readable from a
 * client, by design: artist_applications has no grants at all, and
 * profiles.is_manager / is_admin are never granted to authenticated
 * (docs/SECURITY.md). So there is no select to write here — four functions,
 * each of which raises manager_only or admin_only in Postgres.
 *
 * None of these checks the caller's role first. The functions do it
 * themselves, against profiles rows the caller cannot read, and asking
 * is_manager() here would add a round trip and a second place for the two
 * checks to drift. The page gate decides what to RENDER; this decides nothing.
 *
 * "The call failed" and "the answer is no" stay separate throughout. A failed
 * list_pending_applications() returns status:"error" and never an empty queue,
 * because a queue that reads as empty is a queue nobody works.
 */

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

// ---------------------------------------------------------------------------
// Reads
// ---------------------------------------------------------------------------

export async function listPendingApplications(): Promise<
  Result<PendingApplication[]>
> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("list_pending_applications");

  if (error) return fail("list_pending_applications", error);

  return { status: "ok", data: (data ?? []) as PendingApplication[] };
}

export async function listManagers(): Promise<Result<TeamMember[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("list_managers");

  if (error) return fail("list_managers", error);

  return { status: "ok", data: (data ?? []) as TeamMember[] };
}

/**
 * The signed-in person's own address, for marking their own row on the roster.
 *
 * list_managers() returns no ids — deliberately — so the only way to know
 * which row is yours is to compare the one address you are entitled to know.
 * It matters because removing your own admin role is the dangerous button on
 * that screen, and an unmarked row is how somebody presses it by accident.
 *
 * Null rather than an error when there is no session: the page is already
 * behind the admin gate, and a missing email costs a label, not a decision.
 */
export async function getMyEmail(): Promise<string | null> {
  const user = await getCurrentUser();

  return user?.email ?? null;
}

// ---------------------------------------------------------------------------
// Writes
// ---------------------------------------------------------------------------

/**
 * The decided row, as decide_application() returns it: no ids.
 *
 * applicant_email (0025) is the one address this app can read for somebody
 * other than the caller, and it exists so the decision can be sent to them. It
 * must stay inside the server action — never in a returned state, never in a
 * log, never in a redirect. Null is possible if the auth row has gone, and
 * means "decided, nobody to tell".
 */
export type Decision = {
  status: string;
  artist_name: string;
  decided_at: string;
  applicant_email: string | null;
};

export async function decideApplication(
  applicationId: string,
  approved: boolean,
): Promise<Result<Decision | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("decide_application", {
    p_application_id: applicationId,
    p_approved: approved,
  });

  if (error) return fail("decide_application", error);

  const row = ((data ?? []) as Decision[])[0] ?? null;

  return { status: "ok", data: row };
}

/** What set_manager() and set_admin() both return: a name and both flags. */
export type RoleChange = {
  display_name: string;
  is_manager: boolean;
  is_admin: boolean;
};

export async function setManagerRole(
  email: string,
  enabled: boolean,
): Promise<Result<RoleChange | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_manager", {
    p_email: email,
    p_enabled: enabled,
  });

  if (error) return fail("set_manager", error);

  return { status: "ok", data: ((data ?? []) as RoleChange[])[0] ?? null };
}

export async function setAdminRole(
  email: string,
  enabled: boolean,
): Promise<Result<RoleChange | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_admin", {
    p_email: email,
    p_enabled: enabled,
  });

  if (error) return fail("set_admin", error);

  return { status: "ok", data: ((data ?? []) as RoleChange[])[0] ?? null };
}

/** What set_manager_notifications() returns (0035): a name and the new state. */
export type NotificationChange = {
  display_name: string;
  notifications: boolean;
};

export async function setManagerNotifications(
  email: string,
  enabled: boolean,
): Promise<Result<NotificationChange | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("set_manager_notifications", {
    p_email: email,
    p_enabled: enabled,
  });

  if (error) return fail("set_manager_notifications", error);

  return {
    status: "ok",
    data: ((data ?? []) as NotificationChange[])[0] ?? null,
  };
}
