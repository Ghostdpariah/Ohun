import "server-only";

import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import type { DbError, Result } from "@/lib/artists/applications";
import type {
  OwnerNotice,
  PersonPhoto,
  QueueRow,
  ReportItemType,
  ReportsTab,
  SuspendedRow,
  TakedownRow,
} from "@/lib/reports/constants";

/**
 * The manager and admin RPCs from 0030, in one place.
 *
 * reports, takedowns and suspensions have no client grants at all, so there is
 * no select to write here: every one of these is a SECURITY DEFINER function
 * that raises manager_only (P0026) or admin_only (P0027) itself, against
 * profiles rows the caller cannot read. None of them checks the caller's role
 * first. The page gate decides what to RENDER; the database decides everything
 * else.
 *
 * "The call failed" and "the answer is no" stay separate throughout. A failed
 * queue read is status:"error" and never an empty list, because a queue that
 * reads as empty is a queue nobody works.
 *
 * The acting functions return the OWNER's address and the item's name so the
 * action can email them. That address must stay inside the server action: never
 * in a returned state, a log or a redirect. None of these functions returns, or
 * can return, who reported.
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
  logServerError(`reports:${scope}`, error);
  return { status: "error", error: toDbError(error) };
}

// ---------------------------------------------------------------------------
// Reads
// ---------------------------------------------------------------------------

export async function getReportsQueue(
  view: ReportsTab,
): Promise<Result<QueueRow[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("admin_reports_queue", {
    p_view: view,
  });

  if (error) return fail("admin_reports_queue", error);

  return { status: "ok", data: (data ?? []) as QueueRow[] };
}

/**
 * The photos a manager may look at for a reported person, through the open
 * report and no other way (0030). Hidden ones are never returned.
 */
export async function getPersonPhotos(
  subjectId: string,
): Promise<Result<PersonPhoto[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("report_person_photos", {
    p_subject: subjectId,
  });

  if (error) return fail("report_person_photos", error);

  return { status: "ok", data: (data ?? []) as PersonPhoto[] };
}

/** Admins only. Takedowns still in force, for the Reverse button. */
export async function getTakedowns(): Promise<Result<TakedownRow[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("admin_takedowns");

  if (error) return fail("admin_takedowns", error);

  return { status: "ok", data: (data ?? []) as TakedownRow[] };
}

/** Admins only. Members suspended now, for the Lift button. */
export async function getSuspendedMembers(): Promise<Result<SuspendedRow[]>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("admin_suspended_members");

  if (error) return fail("admin_suspended_members", error);

  return { status: "ok", data: (data ?? []) as SuspendedRow[] };
}

// ---------------------------------------------------------------------------
// Writes
// ---------------------------------------------------------------------------

type NoticeRow = {
  owner_email?: string | null;
  owner_name?: string | null;
  item_label?: string | null;
};

/** Null is possible if the auth row has gone: decided, and nobody to tell. */
function toNotice(data: unknown): OwnerNotice | null {
  const row = (Array.isArray(data) ? data[0] : data) as NoticeRow | undefined;

  if (!row) return null;

  return {
    owner_email: row.owner_email ?? null,
    owner_name: row.owner_name ?? null,
    item_label: row.item_label ?? null,
  };
}

export async function takeDownTrack(
  trackId: string,
): Promise<Result<OwnerNotice | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("take_down_track", {
    p_track_id: trackId,
  });

  if (error) return fail("take_down_track", error);

  return { status: "ok", data: toNotice(data) };
}

export async function takeDownPhoto(
  photoId: string,
): Promise<Result<OwnerNotice | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("take_down_photo", {
    p_photo_id: photoId,
  });

  if (error) return fail("take_down_photo", error);

  return { status: "ok", data: toNotice(data) };
}

export async function suspendMember(
  subjectId: string,
): Promise<Result<OwnerNotice | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("suspend_member", {
    p_subject: subjectId,
  });

  if (error) return fail("suspend_member", error);

  return { status: "ok", data: toNotice(data) };
}

export async function liftSuspension(
  subjectId: string,
): Promise<Result<OwnerNotice | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("lift_suspension", {
    p_subject: subjectId,
  });

  if (error) return fail("lift_suspension", error);

  return { status: "ok", data: toNotice(data) };
}

export async function reverseTakedown(
  takedownId: string,
): Promise<Result<OwnerNotice | null>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("reverse_takedown", {
    p_takedown_id: takedownId,
  });

  if (error) return fail("reverse_takedown", error);

  return { status: "ok", data: toNotice(data) };
}

/** Dismiss, or finish after taking photos down. Returns how many were closed. */
export async function closeReports(
  itemType: ReportItemType,
  itemId: string,
  outcome: "dismissed" | "actioned",
): Promise<Result<number>> {
  const supabase = await createClient();

  const { data, error } = await supabase.rpc("close_reports", {
    p_item_type: itemType,
    p_item_id: itemId,
    p_outcome: outcome,
  });

  if (error) return fail("close_reports", error);

  return { status: "ok", data: typeof data === "number" ? data : 0 };
}
