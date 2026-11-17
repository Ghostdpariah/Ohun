"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { logServerError } from "@/lib/log";
import { applicationNoticeEmail } from "@/lib/email/templates";
import { noticeRecipients, sendNotice } from "@/lib/email/recipients";
import { siteUrl } from "@/lib/env";
import { referralMessage } from "@/lib/referrals/messages";
import { CONTROL_CHARS } from "@/lib/referrals/constants";
import { APPLY_FIELDS, MAX_ARTIST_NAME } from "@/lib/artists/constants";

/**
 * The one write behind /become-artist.
 *
 * apply_to_be_artist(p_artist_name, p_rights_confirmed) takes the rights
 * confirmation as a value and refuses without it (P0023), which is
 * accept_terms()'s shape. So the box is not merely required markup here: the
 * answer travels, and the database is what records it.
 *
 * Everything this checks, the database checks again. The point of checking
 * first is the sentence: a blank name becomes "an artist name is 1 to 40
 * characters" with the field marked, rather than a 23514 the page has to
 * apologise for in general terms.
 *
 * It does NOT re-check whether the caller is already an artist or already has
 * an application open. Both are races by nature — a manager can approve while
 * this form sits on screen — so the only answer worth having is the one the
 * function gives at the moment of writing.
 */

/**
 * Nudge somebody towards the queue. Best effort, and deliberately silent.
 *
 * The application is already filed when this runs. Nothing here may change
 * that, report on it, or slow it down past one request — so every outcome
 * returns void: no address configured, a refusal from Resend, an unset
 * NEXT_PUBLIC_SITE_URL in production. sendEmail() logs its own failures and
 * never throws; the catch is for siteUrl(), which throws by design. The people told
 * are every manager and admin who is switched on (0035), else the fallback address
 * (src/lib/email/recipients.ts); they get one email each.
 *
 * The applicant is never told whether this went. It is not their message and
 * a bounced notification is not their problem.
 */
async function notifyQueue(
  supabase: Awaited<ReturnType<typeof createClient>>,
  artistName: string,
): Promise<void> {
  // Never throws: every failure inside is a fallback to the single address.
  const { to } = await noticeRecipients(supabase);
  if (to.length === 0) return;

  try {
    const message = applicationNoticeEmail(
      artistName,
      `${siteUrl()}/admin/artist-requests`,
    );

    await sendNotice(to, message.subject, message.text);
  } catch {
    logServerError("applications:notify_arrival", {
      code: "unsent",
      message: "could not build the notice",
    });
  }
}

export type ApplyState =
  | { status: "idle" }
  | {
      status: "error";
      title: string;
      message: string;
      /** Marks the control that needs attention, where one does. */
      field?: "name" | "consent";
    };

export async function applyToBeArtist(
  _previous: ApplyState,
  formData: FormData,
): Promise<ApplyState> {
  const name = String(formData.get(APPLY_FIELDS.artistName) ?? "").trim();

  // Absent from the payload when unticked, so presence is the value.
  const rightsConfirmed = formData.get(APPLY_FIELDS.rightsConfirmed) !== null;

  if (name.length < 1 || name.length > MAX_ARTIST_NAME) {
    const copy = referralMessage({ message: "invalid_name" });
    return {
      status: "error",
      title: copy.title,
      message: copy.body,
      field: "name",
    };
  }

  if (CONTROL_CHARS.test(name)) {
    const copy = referralMessage({ message: "invalid_name" });
    return {
      status: "error",
      title: copy.title,
      message: copy.body,
      field: "name",
    };
  }

  if (!rightsConfirmed) {
    const copy = referralMessage({ message: "consent_required" });
    return {
      status: "error",
      title: copy.title,
      message: copy.body,
      field: "consent",
    };
  }

  const supabase = await createClient();

  const { error } = await supabase.rpc("apply_to_be_artist", {
    p_artist_name: name,
    p_rights_confirmed: rightsConfirmed,
  });

  if (error) {
    logServerError("applications:apply_to_be_artist", error);

    const copy = referralMessage(error);

    // Only the two refusals the person can act on in the field get it marked.
    // already_artist and application_pending are about the account, not the
    // text they typed, and pointing at the input would be misdirection.
    const isNameProblem =
      error.message === "artist_name_taken" || error.message === "invalid_name";

    return {
      status: "error",
      title: copy.title,
      message: copy.body,
      field: isNameProblem ? "name" : undefined,
    };
  }

  // After the write, and it cannot undo one. A queue nobody is told about is
  // a queue that waits until somebody thinks to look at it.
  await notifyQueue(supabase, name);

  /*
    No redirect. The page re-reads my_artist_application() and renders the
    pending state in place of the form, which is the whole answer: the form is
    gone and the screen says what happens next. A redirect to the same route
    would do the same thing with a navigation nobody needs.

    /settings is revalidated too, because its "Become an artist" row carries
    the status as its value.
  */
  revalidatePath("/become-artist");
  revalidatePath("/settings");

  return { status: "idle" };
}
